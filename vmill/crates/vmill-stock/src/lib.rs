//! Dedicated CPU stock engine. Fixed +Z finite flat-cylinder sweeps over tiled
//! Z dexels. Simulation geometry is f64; display triangles are f32.
//! No turning/tilted-cutter or machine/controller interpretation is implied.
use serde::{Deserialize, Serialize};
use std::cell::RefCell;
use std::collections::BTreeMap;
const TILE: usize = 64;
const MAX_CELLS: usize = 50_000_000;
type Span = [f64; 2];
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Spec {
    pub size: [f64; 3],
    pub center: [f64; 3],
    pub cell: f64,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Sample {
    pub time: f64,
    pub tip: [f64; 3],
    pub tool: i32,
    pub motion: i32,
    pub radius: f64,
    pub cut_length: f64,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Arc {
    pub center: [f64; 2],
    pub sweep: f64,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Primitive {
    pub start_time: f64,
    pub end_time: f64,
    pub start: [f64; 3],
    pub end: [f64; 3],
    pub tool: i32,
    pub radius: f64,
    pub cut_length: f64,
    pub arc: Option<Arc>,
}
#[derive(Clone, Copy, Debug)]
pub struct FlatEnd {
    pub radius: f64,
    pub length: f64,
}
#[derive(Clone)]
enum Tile {
    Uniform(Vec<Span>),
    Mixed {
        top: Vec<f64>,
        extra: BTreeMap<usize, Vec<Span>>,
    },
}
#[derive(Clone, Copy)]
enum Column<'a> {
    Empty,
    One(Span),
    Many(&'a [Span]),
}
impl<'a> Column<'a> {
    fn each(self, mut f: impl FnMut(Span)) {
        match self {
            Self::Empty => {}
            Self::One(s) => f(s),
            Self::Many(s) => s.iter().copied().for_each(f),
        }
    }
    fn vec(self) -> Vec<Span> {
        let mut out = vec![];
        self.each(|s| out.push(s));
        out
    }
}
fn subtract(old: &[Span], cut: Span) -> Vec<Span> {
    let mut out = Vec::with_capacity(old.len() + 1);
    for &[lo, hi] in old {
        if cut[1] <= lo || cut[0] >= hi {
            out.push([lo, hi]);
            continue;
        }
        if cut[0] > lo {
            out.push([lo, cut[0].min(hi)]);
        }
        if cut[1] < hi {
            out.push([cut[1].max(lo), hi]);
        }
    }
    out
}
// Wall extraction is called for every cell edge. Common zero/one/two-span
// differences stay on the stack instead of allocating vectors per edge.
#[derive(PartialEq,Debug)]
enum WallSpans { Inline{values:[Span;2],len:usize}, Heap(Vec<Span>) }
impl WallSpans {
    fn inline(spans:&[Span])->Self {
        let mut values=[[0.;2];2];values[..spans.len()].copy_from_slice(spans);
        Self::Inline{values,len:spans.len()}
    }
    fn slice(&self)->&[Span] {match self {Self::Inline{values,len}=>&values[..*len],Self::Heap(v)=>v}}
    fn exposed(own:Column<'_>,other:Column<'_>)->Self {
        match (own,other) {
            (Column::Empty,_)=>Self::inline(&[]),
            (Column::One(a),Column::Empty)=>Self::inline(&[a]),
            (Column::One(a),Column::One(b))=>{
                if b[1]<=a[0]||b[0]>=a[1] {return Self::inline(&[a]);}
                let mut values=[[0.;2];2];let mut len=0;
                if b[0]>a[0] {values[len]=[a[0],b[0].min(a[1])];len+=1;}
                if b[1]<a[1] {values[len]=[b[1].max(a[0]),a[1]];len+=1;}
                Self::Inline{values,len}
            }
            _=>{
                let mut spans=own.vec();other.each(|s|spans=subtract(&spans,s));
                if spans.len()<=2 {Self::inline(&spans)} else {Self::Heap(spans)}
            }
        }
    }
}
fn distance2(p: [f64; 2], a: [f64; 3], b: [f64; 3]) -> f64 {
    let vx = b[0] - a[0];
    let vy = b[1] - a[1];
    let d = vx * vx + vy * vy;
    let q = if d > 1e-20 {
        ((p[0] - a[0]) * vx + (p[1] - a[1]) * vy) / d
    } else {
        0.
    }
    .clamp(0., 1.);
    (p[0] - a[0] - q * vx).powi(2) + (p[1] - a[1] - q * vy).powi(2)
}
pub struct Stock {
    pub spec: Spec,
    pub nx: usize,
    pub ny: usize,
    dx: f64,
    dy: f64,
    x0: f64,
    y0: f64,
    bottom: f64,
    top: f64,
    tiles: Vec<Tile>,
    mesh_cache: RefCell<Vec<Option<Mesh>>>,
    mesh_sent: RefCell<Vec<bool>>,
    tx: usize,
    samples: Vec<Sample>,
    primitives: Option<Vec<Primitive>>,
    primitive_index: usize,
    index: usize,
    pub time: f64,
}
#[derive(Clone, Debug)]
pub struct Mesh {
    pub positions: Vec<f32>,
    pub indices: Vec<u32>,
    pub before: f64,
    pub after: f64,
    pub time: f64,
    pub cell: f64,
    pub allocated_bytes: usize,
}
/// Changed display tiles; empty geometry replaces a tile that was fully removed.
pub struct MeshDelta {
    pub tiles: Vec<(usize, Mesh)>,
    pub tile_count: usize,
    pub before: f64,
    pub after: f64,
    pub time: f64,
    pub cell: f64,
    pub allocated_bytes: usize,
}
impl MeshDelta {
    /// Version 3 omits predictable quad indices, preserving identical triangles.
    pub fn encode_compact_packet(&self,cut_ms:f64,mesh_ms:f64,tolerance:Option<f64>)->Vec<u8> {
        let quad:Vec<bool>=self.tiles.iter().map(|(_,m)|m.positions.len()%12==0 && m.indices.len()==m.positions.len()/2 && m.indices.chunks_exact(6).enumerate().all(|(q,v)|{let i=(q*4) as u32;v==[i,i+1,i+2,i,i+2,i+3]})).collect();
        let mut bytes=Vec::with_capacity(80+self.tiles.iter().zip(&quad).map(|((_,m),q)|16+4*(m.positions.len()+if *q {0}else{m.indices.len()})).sum::<usize>());
        for word in [0x5653544bu32,3,self.tiles.len() as u32,self.tile_count as u32]{bytes.extend_from_slice(&word.to_le_bytes());}
        for value in [self.before,self.after,self.time,self.cell,self.allocated_bytes as f64,cut_ms,mesh_ms,tolerance.unwrap_or(f64::NAN)]{bytes.extend_from_slice(&value.to_le_bytes());}
        for ((id,m),q) in self.tiles.iter().zip(quad){
            for word in [*id as u32,m.positions.len() as u32,m.indices.len() as u32,u32::from(q)]{bytes.extend_from_slice(&word.to_le_bytes());}
            for v in &m.positions {bytes.extend_from_slice(&v.to_le_bytes());}
            if !q {for v in &m.indices {bytes.extend_from_slice(&v.to_le_bytes());}}
        }
        bytes
    }
    /// Binary transport stays in the optimized stock crate, including in dev builds.
    /// Large meshes must not be encoded float-by-float by the unoptimized UI host.
    pub fn encode_packet(&self, cut_ms:f64, mesh_ms:f64, tolerance:Option<f64>)->Vec<u8> {
        let mut bytes=Vec::with_capacity(80+self.tiles.iter().map(|(_,t)|16+4*(t.positions.len()+t.indices.len())).sum::<usize>());
        for word in [0x5653544bu32,2,self.tiles.len() as u32,self.tile_count as u32] {bytes.extend_from_slice(&word.to_le_bytes());}
        for value in [self.before,self.after,self.time,self.cell,self.allocated_bytes as f64,cut_ms,mesh_ms,tolerance.unwrap_or(f64::NAN)] {bytes.extend_from_slice(&value.to_le_bytes());}
        for (id,tile) in &self.tiles {
            for word in [*id as u32,tile.positions.len() as u32,tile.indices.len() as u32,0] {bytes.extend_from_slice(&word.to_le_bytes());}
            for value in &tile.positions {bytes.extend_from_slice(&value.to_le_bytes());}
            for value in &tile.indices {bytes.extend_from_slice(&value.to_le_bytes());}
        }
        bytes
    }
}
impl Stock {
    pub fn new(spec: Spec, samples: Vec<Sample>) -> Result<Self, String> {
        if !spec.size.iter().all(|v| v.is_finite() && *v > 0.)
            || !spec.center.iter().all(|v| v.is_finite())
            || !spec.cell.is_finite()
            || spec.cell <= 0.
        {
            return Err("Invalid stock dimensions or grid".into());
        }
        let nx = (spec.size[0] / spec.cell).ceil() as usize;
        let ny = (spec.size[1] / spec.cell).ceil() as usize;
        if nx == 0 || ny == 0 || nx.checked_mul(ny).is_none_or(|n| n > MAX_CELLS) {
            return Err("Stock grid exceeds 50 million cells".into());
        }
        if samples.len() > 100_000 {
            return Err("Stock path sample limit".into());
        }
        let mut previous = f64::NEG_INFINITY;
        for s in &samples {
            if !s.time.is_finite()
                || s.time < previous
                || !s.tip.iter().all(|v| v.is_finite())
                || !s.radius.is_finite()
                || s.radius < 0.
                || !s.cut_length.is_finite()
                || s.cut_length < 0.
            {
                return Err("Invalid stock path samples".into());
            }
            previous = s.time;
        }
        let bottom = spec.center[2] - spec.size[2] / 2.;
        let top = bottom + spec.size[2];
        let tx = nx.div_ceil(TILE);
        let ty = ny.div_ceil(TILE);
        let tiles = vec![Tile::Uniform(vec![[bottom, top]]); tx * ty];
        Ok(Self {
            dx: spec.size[0] / nx as f64,
            dy: spec.size[1] / ny as f64,
            x0: spec.center[0] - spec.size[0] / 2.,
            y0: spec.center[1] - spec.size[1] / 2.,
            spec,
            nx,
            ny,
            bottom,
            top,
            tiles,
            mesh_cache: RefCell::new((0..tx * ty).map(|_| None).collect()),
            mesh_sent: RefCell::new(vec![false; tx * ty]),
            tx,
            samples,
            primitives: None,
            primitive_index: 0,
            index: 1,
            time: f64::NEG_INFINITY,
        })
    }
    pub fn reset(&mut self) {
        self.mesh_sent.get_mut().fill(false);
        self.mesh_cache.get_mut().iter_mut().for_each(|m| *m = None);
        for t in &mut self.tiles {
            *t = Tile::Uniform(vec![[self.bottom, self.top]]);
        }
        self.primitive_index = 0;
        self.index = 1;
        self.time = f64::NEG_INFINITY;
    }
    fn dimensions(&self, id: usize) -> (usize, usize) {
        (
            (self.nx - (id % self.tx) * TILE).min(TILE),
            (self.ny - (id / self.tx) * TILE).min(TILE),
        )
    }
    fn column(&self, x: usize, y: usize) -> Column<'_> {
        if x >= self.nx || y >= self.ny {
            return Column::Empty;
        }
        let id = (y / TILE) * self.tx + x / TILE;
        let (w, _) = self.dimensions(id);
        let local = (y % TILE) * w + x % TILE;
        match &self.tiles[id] {
            Tile::Uniform(s) => match s.len() {
                0 => Column::Empty,
                1 => Column::One(s[0]),
                _ => Column::Many(s),
            },
            Tile::Mixed { top, extra } => {
                if let Some(s) = extra.get(&local) {
                    Column::Many(s)
                } else if top[local] > self.bottom {
                    Column::One([self.bottom, top[local]])
                } else {
                    Column::Empty
                }
            }
        }
    }
    pub fn intervals(&self, x: usize, y: usize) -> Vec<Span> {
        self.column(x, y).vec()
    }
    fn materialize(&mut self, id: usize) {
        if let Tile::Uniform(s) = &self.tiles[id] {
            let (w, h) = self.dimensions(id);
            let n = w * h;
            let mut extra = BTreeMap::new();
            let height = if s.len() == 1 && s[0][0] == self.bottom {
                s[0][1]
            } else if s.is_empty() {
                self.bottom
            } else {
                for i in 0..n {
                    extra.insert(i, s.clone());
                }
                self.bottom
            };
            self.tiles[id] = Tile::Mixed {
                top: vec![height; n],
                extra,
            };
        }
    }
    fn set_cut(&mut self, id: usize, index: usize, cut: Span) -> bool {
        if let Tile::Uniform(spans) = &self.tiles[id] {
            if spans.iter().all(|s| cut[1] <= s[0] || cut[0] >= s[1]) {
                return false;
            }
        }
        self.materialize(id);
        let bottom = self.bottom;
        if let Tile::Mixed { top, extra } = &mut self.tiles[id] {
            if let Some(old) = extra.get(&index) {
                if old.iter().all(|s| cut[1] <= s[0] || cut[0] >= s[1]) {
                    return false;
                }
                let next = subtract(old, cut);
                extra.remove(&index);
                if next.len() == 1 && next[0][0] == bottom {
                    top[index] = next[0][1];
                } else if next.is_empty() {
                    top[index] = bottom;
                } else {
                    extra.insert(index, next);
                }
                return true;
            }
            let h = top[index];
            if h <= bottom || cut[0] >= h || cut[1] <= bottom {
                return false;
            }
            if cut[1] >= h {
                top[index] = h.min(cut[0]).max(bottom);
            } else {
                extra.insert(index, subtract(&[[bottom, h]], cut));
            }
            return true;
        }
        false
    }
    fn compact(&mut self, id: usize) {
        if let Tile::Mixed { top, extra } = &self.tiles[id] {
            if extra.is_empty() && top.iter().all(|h| *h == top[0]) {
                self.tiles[id] = Tile::Uniform(if top[0] <= self.bottom {
                    vec![]
                } else {
                    vec![[self.bottom, top[0]]]
                });
            }
        }
    }
    fn full_cut(&mut self, id: usize, cut: Span) -> bool {
        if let Tile::Uniform(old) = &self.tiles[id] {
            let next = subtract(old, cut);
            if *old == next {
                return false;
            }
            self.tiles[id] = Tile::Uniform(next);
            return true;
        }
        if cut[1] >= self.top {
            if let Tile::Mixed { top, extra } = &self.tiles[id] {
                if extra.is_empty() && top.iter().all(|h| *h >= cut[0]) {
                    let height = cut[0].max(self.bottom);
                    let changed = top.iter().any(|h| *h != height);
                    self.tiles[id] = Tile::Uniform(if height <= self.bottom {
                        vec![]
                    } else {
                        vec![[self.bottom, height]]
                    });
                    return changed;
                }
            }
        }
        let (w, h) = self.dimensions(id);
        let mut changed = false;
        for index in 0..w * h {
            changed |= self.set_cut(id, index, cut);
        }
        self.compact(id);
        changed
    }
    fn invalidate_tile(&mut self, id: usize) { self.invalidate_boundaries(id,15); }
    fn invalidate_boundaries(&mut self, id: usize, boundaries:u8) {
        let tx = id % self.tx;
        let cache = self.mesh_cache.get_mut();
        let sent = self.mesh_sent.get_mut();
        let mut dirty=[id;5];let mut count=1;
        if boundaries&1!=0 && tx>0 {dirty[count]=id-1;count+=1;}
        if boundaries&2!=0 && tx+1<self.tx {dirty[count]=id+1;count+=1;}
        if boundaries&4!=0 && id>=self.tx {dirty[count]=id-self.tx;count+=1;}
        if boundaries&8!=0 && id+self.tx<cache.len() {dirty[count]=id+self.tx;count+=1;}
        for &id in &dirty[..count] {cache[id]=None;sent[id]=false;}
    }
    pub fn cut_line(
        &mut self,
        a: [f64; 3],
        b: [f64; 3],
        cutter: FlatEnd,
        cancel: &impl Fn() -> bool,
    ) -> Result<(), String> {
        if !a.iter().chain(b.iter()).all(|v| v.is_finite())
            || !cutter.radius.is_finite()
            || cutter.radius <= 0.
            || !cutter.length.is_finite()
            || cutter.length <= 0.
        {
            return Err("Invalid flat-end sweep".into());
        }
        if cancel() {
            return Err("Stock calculation cancelled".into());
        }
        let r = cutter.radius;
        let vx = b[0] - a[0];
        let vy = b[1] - a[1];
        let dz = b[2] - a[2];
        let d = vx * vx + vy * vy;
        if a[2].min(b[2]) >= self.top || a[2].max(b[2]) + cutter.length <= self.bottom {
            return Ok(());
        }
        let low_x = a[0].min(b[0]) - r;
        let high_x = a[0].max(b[0]) + r;
        let low_y = a[1].min(b[1]) - r;
        let high_y = a[1].max(b[1]) + r;
        if high_x < self.x0
            || low_x > self.x0 + self.spec.size[0]
            || high_y < self.y0
            || low_y > self.y0 + self.spec.size[1]
        {
            return Ok(());
        }
        let ix0 = (((low_x - self.x0) / self.dx).floor() as isize).clamp(0, self.nx as isize - 1)
            as usize;
        let ix1 = (((high_x - self.x0) / self.dx).floor() as isize).clamp(0, self.nx as isize - 1)
            as usize;
        let iy0 = (((low_y - self.y0) / self.dy).floor() as isize).clamp(0, self.ny as isize - 1)
            as usize;
        let iy1 = (((high_y - self.y0) / self.dy).floor() as isize).clamp(0, self.ny as isize - 1)
            as usize;
        for ty in iy0 / TILE..=iy1 / TILE {
            for tx in ix0 / TILE..=ix1 / TILE {
                if cancel() {
                    return Err("Stock calculation cancelled".into());
                }
                let id = ty * self.tx + tx;
                let (w, h) = self.dimensions(id);
                let xbase = tx * TILE;
                let ybase = ty * TILE;
                if let Tile::Uniform(spans) = &self.tiles[id] {
                    let lo = a[2].min(b[2]);
                    let hi = a[2].max(b[2]) + cutter.length;
                    if spans.iter().all(|s| hi <= s[0] || lo >= s[1]) {
                        continue;
                    }
                }
                let corners = [
                    [
                        self.x0 + (xbase as f64 + 0.5) * self.dx,
                        self.y0 + (ybase as f64 + 0.5) * self.dy,
                    ],
                    [
                        self.x0 + ((xbase + w) as f64 - 0.5) * self.dx,
                        self.y0 + (ybase as f64 + 0.5) * self.dy,
                    ],
                    [
                        self.x0 + (xbase as f64 + 0.5) * self.dx,
                        self.y0 + ((ybase + h) as f64 - 0.5) * self.dy,
                    ],
                    [
                        self.x0 + ((xbase + w) as f64 - 0.5) * self.dx,
                        self.y0 + ((ybase + h) as f64 - 0.5) * self.dy,
                    ],
                ];
                let full = if dz == 0. {
                    corners.iter().all(|p| distance2(*p, a, b) <= r * r)
                } else {
                    corners.iter().all(|p| {
                        (p[0] - a[0]).powi(2) + (p[1] - a[1]).powi(2) <= r * r
                            && (p[0] - b[0]).powi(2) + (p[1] - b[1]).powi(2) <= r * r
                    })
                };
                if full {
                    if self.full_cut(id, [a[2].min(b[2]), a[2].max(b[2]) + cutter.length]) {
                        self.invalidate_tile(id);
                    }
                    continue;
                }
                let mut changed = false;let mut boundaries=0u8;
                let mut record=|hit:bool,x:usize,y:usize|{
                    if hit {changed=true;
                        if x==0 {boundaries|=1;} if x+1==w {boundaries|=2;}
                        if y==0 {boundaries|=4;} if y+1==h {boundaries|=8;}
                    }
                };
                for y in iy0.max(ybase)..=iy1.min(ybase + h - 1) {
                    for x in ix0.max(xbase)..=ix1.min(xbase + w - 1) {
                        let px = self.x0 + (x as f64 + 0.5) * self.dx;
                        let py = self.y0 + (y as f64 + 0.5) * self.dy;
                        // Constant-depth milling only needs XY capsule membership.
                        // Avoid solving a quadratic contact interval (and sqrt) per
                        // dexel when its Z cut is already known exactly.
                        if dz == 0. {
                            let q = if d > 1e-20 { (((px-a[0])*vx+(py-a[1])*vy)/d).clamp(0.,1.) } else { 0. };
                            if (px-a[0]-vx*q).powi(2)+(py-a[1]-vy*q).powi(2) <= r*r {
                                record(self.set_cut(id,(y-ybase)*w+x-xbase,[a[2],a[2]+cutter.length]),x-xbase,y-ybase);
                            }
                            continue;
                        }
                        let (enter, exit) = if d > 1e-20 {
                            let q = ((px - a[0]) * vx + (py - a[1]) * vy) / d;
                            let perp = (px - a[0] - vx * q).powi(2) + (py - a[1] - vy * q).powi(2);
                            if perp > r * r {
                                continue;
                            }
                            let half = ((r * r - perp).max(0.) / d).sqrt();
                            let e = (q - half).max(0.);
                            let f = (q + half).min(1.);
                            if e > f {
                                continue;
                            }
                            (e, f)
                        } else {
                            if (px - a[0]).powi(2) + (py - a[1]).powi(2) > r * r {
                                continue;
                            }
                            (0., 1.)
                        };
                        let z1 = a[2] + dz * enter;
                        let z2 = a[2] + dz * exit;
                        record(self.set_cut(
                            id,
                            (y - ybase) * w + x - xbase,
                            [z1.min(z2), z1.max(z2) + cutter.length],
                        ),x-xbase,y-ybase);
                    }
                }
                if changed {
                    self.compact(id);
                    self.invalidate_boundaries(id,boundaries);
                }
            }
        }
        Ok(())
    }
    /// Helical XY arcs are subdivided by geometric sagitta, independent of feed/FPS.
    pub fn cut_arc_xy(
        &mut self,
        start: [f64; 3],
        center: [f64; 2],
        end_z: f64,
        sweep: f64,
        cutter: FlatEnd,
        tolerance: f64,
        cancel: &impl Fn() -> bool,
    ) -> Result<(), String> {
        if !start.iter().chain(center.iter()).all(|v| v.is_finite())
            || !end_z.is_finite()
            || !sweep.is_finite()
            || sweep.abs() > 100. * std::f64::consts::TAU
            || !tolerance.is_finite()
            || tolerance <= 0.
        {
            return Err("Invalid arc/tolerance".into());
        }
        let radius = (start[0] - center[0]).hypot(start[1] - center[1]);
        if radius <= 0. {
            return Err("Arc has zero radius".into());
        }
        let angle = 2. * (1. - (tolerance / radius).min(1.)).acos();
        let count = (sweep.abs() / angle).ceil().max(1.) as usize;
        if count > 1_000_000 {
            return Err("Arc refinement limit".into());
        }
        let phase = (start[1] - center[1]).atan2(start[0] - center[0]);
        let mut a = start;
        for i in 1..=count {
            let q = i as f64 / count as f64;
            let theta = phase + sweep * q;
            let b = [
                center[0] + radius * theta.cos(),
                center[1] + radius * theta.sin(),
                start[2] + (end_z - start[2]) * q,
            ];
            self.cut_line(a, b, cutter, cancel)?;
            a = b;
        }
        Ok(())
    }
    pub fn set_primitives(&mut self, primitives: Vec<Primitive>) -> Result<(), String> {
        if primitives.len() > 100_000 {
            return Err("Stock primitive limit".into());
        }
        let mut previous = f64::NEG_INFINITY;
        for p in &primitives {
            if ![p.start_time, p.end_time, p.radius, p.cut_length]
                .iter()
                .chain(p.start.iter())
                .chain(p.end.iter())
                .all(|v| v.is_finite())
                || p.start_time < previous - 1e-9
                || p.end_time <= p.start_time
                || p.tool <= 0
                || p.radius <= 0.
                || p.cut_length <= 0.
            {
                return Err("Invalid stock primitive".into());
            }
            if let Some(arc) = &p.arc {
                if !arc.center.iter().all(|v| v.is_finite())
                    || !arc.sweep.is_finite()
                    || arc.sweep.abs() < 1e-12
                    || arc.sweep.abs() > 100. * std::f64::consts::TAU
                {
                    return Err("Invalid stock arc".into());
                }
                let r = (p.start[0] - arc.center[0]).hypot(p.start[1] - arc.center[1]);
                let phase =
                    (p.start[1] - arc.center[1]).atan2(p.start[0] - arc.center[0]) + arc.sweep;
                if r <= 1e-10
                    || (arc.center[0] + r * phase.cos() - p.end[0])
                        .hypot(arc.center[1] + r * phase.sin() - p.end[1])
                        > 1e-5
                {
                    return Err("Stock arc endpoint mismatch".into());
                }
            }
            previous = p.end_time;
        }
        self.primitives = Some(primitives);
        self.reset();
        Ok(())
    }
    pub fn path_tolerance(&self) -> Option<f64> {
        self.primitives
            .as_ref()
            .map(|_| (self.spec.cell * 0.1).min(0.005))
    }
    fn seek_primitives(&mut self, time: f64, cancel: &impl Fn() -> bool) -> Result<(), String> {
        while self.primitive_index < self.primitives.as_ref().unwrap().len() {
            if cancel() {
                return Err("Stock calculation cancelled".into());
            }
            let p = self.primitives.as_ref().unwrap()[self.primitive_index].clone();
            if time <= p.start_time {
                break;
            }
            let from = self.time.max(p.start_time);
            let to = time.min(p.end_time);
            if to > from {
                let point = |t: f64| {
                    let q = ((t - p.start_time) / (p.end_time - p.start_time)).clamp(0., 1.);
                    let mut v = std::array::from_fn(|i| p.start[i] + (p.end[i] - p.start[i]) * q);
                    if let Some(arc) = &p.arc {
                        let r = (p.start[0] - arc.center[0]).hypot(p.start[1] - arc.center[1]);
                        let a = (p.start[1] - arc.center[1]).atan2(p.start[0] - arc.center[0])
                            + arc.sweep * q;
                        v[0] = arc.center[0] + r * a.cos();
                        v[1] = arc.center[1] + r * a.sin();
                    }
                    v
                };
                let cutter = FlatEnd {
                    radius: p.radius,
                    length: p.cut_length,
                };
                if let Some(arc) = &p.arc {
                    // Subdivision is anchored to the entire primitive, not to
                    // refresh times. Splitting a seek cannot change the path.
                    let radius = (p.start[0] - arc.center[0]).hypot(p.start[1] - arc.center[1]);
                    let angle =
                        2. * (1. - (self.path_tolerance().unwrap() / radius).min(1.)).acos();
                    let count = (arc.sweep.abs() / angle).ceil().max(1.) as usize;
                    if count > 1_000_000 {
                        return Err("Arc refinement limit".into());
                    }
                    let duration = p.end_time - p.start_time;
                    let lo = ((from - p.start_time) / duration).clamp(0., 1.);
                    let hi = ((to - p.start_time) / duration).clamp(0., 1.);
                    let first = (lo * count as f64).floor() as usize;
                    let last = ((hi * count as f64).ceil() as usize).min(count);
                    for n in first..last {
                        let q0 = n as f64 / count as f64;
                        let q1 = (n + 1) as f64 / count as f64;
                        let a = point(p.start_time + q0 * duration);
                        let b = point(p.start_time + q1 * duration);
                        let at = |q: f64| {
                            std::array::from_fn(|i| {
                                a[i] + (b[i] - a[i]) * ((q - q0) / (q1 - q0)).clamp(0., 1.)
                            })
                        };
                        self.cut_line(at(lo.max(q0)), at(hi.min(q1)), cutter, cancel)?;
                    }
                } else {
                    self.cut_line(point(from), point(to), cutter, cancel)?;
                }
            }
            if time < p.end_time {
                break;
            }
            self.primitive_index += 1;
        }
        self.time = time;
        Ok(())
    }
    pub fn seek(&mut self, time: f64, cancel: &impl Fn() -> bool) -> Result<(), String> {
        if !time.is_finite() {
            return Err("Invalid stock time".into());
        }
        if time < self.time {
            self.reset();
        }
        if self.primitives.is_some() {
            return self.seek_primitives(time, cancel);
        }
        while self.index < self.samples.len() {
            if cancel() {
                return Err("Stock calculation cancelled".into());
            }
            let a = self.samples[self.index - 1].clone();
            let mut b = self.samples[self.index].clone();
            if time < a.time {
                break;
            }
            let partial = time < b.time;
            if partial {
                let q = (time - a.time) / (b.time - a.time);
                for i in 0..3 {
                    b.tip[i] = a.tip[i] + (b.tip[i] - a.tip[i]) * q;
                }
            }
            if a.tool == b.tool && b.tool > 0 && b.motion != 0 && b.radius > 0. && b.cut_length > 0.
            {
                self.cut_line(
                    a.tip,
                    b.tip,
                    FlatEnd {
                        radius: b.radius,
                        length: b.cut_length,
                    },
                    cancel,
                )?;
            }
            if partial {
                break;
            }
            self.index += 1;
        }
        self.time = time;
        Ok(())
    }
    pub fn allocated_bytes(&self) -> usize {
        self.tiles
            .iter()
            .map(|t| match t {
                Tile::Uniform(s) => std::mem::size_of::<Tile>() + s.capacity() * 16,
                Tile::Mixed { top, extra } => {
                    std::mem::size_of::<Tile>()
                        + top.capacity() * 8
                        + extra
                            .values()
                            .map(|s| s.capacity() * 16 + 48)
                            .sum::<usize>()
                }
            })
            .sum()
    }
    /// Re-send a complete display baseline after a transport/decoder failure.
    /// Retained material and cached geometry remain unchanged.
    pub fn resend_mesh(&self) {
        self.mesh_sent.borrow_mut().fill(false);
    }
    pub fn mesh_delta(&self, cancel: &impl Fn() -> bool) -> Result<MeshDelta, String> {
        let mut cache = self.mesh_cache.borrow_mut();
        let mut sent = self.mesh_sent.borrow_mut();
        let mut tiles = Vec::new();
        let mut after = 0.;
        let mut vertices = 0;
        for id in 0..self.tiles.len() {
            if cancel() {
                return Err("Stock calculation cancelled".into());
            }
            if cache[id].is_none() {
                cache[id] = Some(self.tile_mesh(id, cancel)?);
            }
            let mesh = cache[id].as_ref().unwrap();
            vertices += mesh.positions.len() / 3;
            if vertices > 8_000_000 {
                return Err("Stock display mesh exceeds vertex budget; use a coarser grid".into());
            }
            after += mesh.after;
            if !sent[id] {
                tiles.push((id, mesh.clone()));
            }
        }
        // Commit emission only after all tiles pass cancellation and budgets.
        for (id, _) in &tiles {
            sent[*id] = true;
        }
        Ok(MeshDelta {
            tiles,
            tile_count: self.tiles.len(),
            before: self.spec.size.iter().product(),
            after,
            time: self.time,
            cell: self.spec.cell,
            allocated_bytes: self.allocated_bytes(),
        })
    }
    pub fn mesh(&self, cancel: &impl Fn() -> bool) -> Result<Mesh, String> {
        let mut m = Mesh {
            positions: vec![],
            indices: vec![],
            before: self.spec.size.iter().product(),
            after: 0.,
            time: self.time,
            cell: self.spec.cell,
            allocated_bytes: self.allocated_bytes(),
        };
        let mut cache = self.mesh_cache.borrow_mut();
        for id in 0..self.tiles.len() {
            if cancel() {
                return Err("Stock calculation cancelled".into());
            }
            if cache[id].is_none() {
                cache[id] = Some(self.tile_mesh(id, cancel)?);
            }
            let tile = cache[id].as_ref().unwrap();
            if (m.positions.len() + tile.positions.len()) / 3 > 8_000_000 {
                return Err("Stock display mesh exceeds vertex budget; use a coarser grid".into());
            }
            let base = (m.positions.len() / 3) as u32;
            m.positions.extend_from_slice(&tile.positions);
            m.indices.extend(tile.indices.iter().map(|i| i + base));
            m.after += tile.after;
        }
        Ok(m)
    }
    fn tile_mesh(&self, id: usize, cancel: &impl Fn() -> bool) -> Result<Mesh, String> {
        if cancel() {
            return Err("Stock calculation cancelled".into());
        }
        let mut m = Mesh {
            positions: vec![],
            indices: vec![],
            before: 0.,
            after: 0.,
            time: self.time,
            cell: self.spec.cell,
            allocated_bytes: 0,
        };
        let (w, h) = self.dimensions(id);
        let xb = (id % self.tx) * TILE;
        let yb = (id / self.tx) * TILE;
        let x0 = self.x0 + xb as f64 * self.dx;
        let y0 = self.y0 + yb as f64 * self.dy;
        if let Tile::Uniform(s) = &self.tiles[id] {
            for span in s {
                m.after += (span[1] - span[0]) * w as f64 * h as f64 * self.dx * self.dy;
                m.horizontal(
                    x0,
                    y0,
                    x0 + w as f64 * self.dx,
                    y0 + h as f64 * self.dy,
                    *span,
                )?;
            }
        } else {
            let mut used = vec![false; w * h];
            for y in 0..h {
                for x in 0..w {
                    let local = y * w + x;
                    let col = self.column(xb + x, yb + y);
                    col.each(|s| m.after += (s[1] - s[0]) * self.dx * self.dy);
                    if used[local] {
                        continue;
                    }
                    if let Column::One(span) = col {
                        let mut rw = 1;
                        while x + rw < w
                            && !used[y * w + x + rw]
                            && matches!(self.column(xb+x+rw,yb+y),Column::One(s)if s==span)
                        {
                            rw += 1;
                        }
                        let mut rh = 1;
                        'rows: while y + rh < h {
                            for xx in x..x + rw {
                                if used[(y + rh) * w + xx]
                                    || !matches!(self.column(xb+xx,yb+y+rh),Column::One(s)if s==span)
                                {
                                    break 'rows;
                                }
                            }
                            rh += 1;
                        }
                        for yy in y..y + rh {
                            used[yy * w + x..yy * w + x + rw].fill(true);
                        }
                        m.horizontal(
                            x0 + x as f64 * self.dx,
                            y0 + y as f64 * self.dy,
                            x0 + (x + rw) as f64 * self.dx,
                            y0 + (y + rh) as f64 * self.dy,
                            span,
                        )?;
                    } else {
                        for span in col.vec() {
                            m.horizontal(
                                x0 + x as f64 * self.dx,
                                y0 + y as f64 * self.dy,
                                x0 + (x + 1) as f64 * self.dx,
                                y0 + (y + 1) as f64 * self.dy,
                                span,
                            )?;
                        }
                    }
                }
            }
        }
        // Merge adjacent coplanar wall spans exactly. This changes only the display
        // tessellation: dexel intervals and computed volume remain untouched.
        let uniform = matches!(&self.tiles[id], Tile::Uniform(_));
        for side in 0..4 {
            let (lines, length) = if side < 2 { (w, h) } else { (h, w) };
            for line in 0..lines {
                if cancel() { return Err("Stock calculation cancelled".into()); }
                if uniform && ((side == 0 || side == 2) && line > 0
                    || (side == 1 || side == 3) && line + 1 < lines) { continue; }
                let exposed = |along: usize| {
                    let (gx, gy) = if side < 2 { (xb + line, yb + along) } else { (xb + along, yb + line) };
                    let own = self.column(gx, gy);
                    let other = match side {
                        0 => if gx > 0 { self.column(gx-1,gy) } else { Column::Empty },
                        1 => self.column(gx+1,gy),
                        2 => if gy > 0 { self.column(gx,gy-1) } else { Column::Empty },
                        _ => self.column(gx,gy+1),
                    };
                    WallSpans::exposed(own,other)
                };
                let mut start=0;
                let mut spans=exposed(0);
                for end in 1..=length {
                    let next=if end<length {exposed(end)} else {WallSpans::inline(&[])};
                    if end<length && next==spans {continue;}
                    if !spans.slice().is_empty() {
                        let (x,y,xend,yend)=if side<2 {(line,start,line+1,end)} else {(start,line,end,line+1)};
                        let a=x0+x as f64*self.dx;let b=x0+xend as f64*self.dx;
                        let c=y0+y as f64*self.dy;let d=y0+yend as f64*self.dy;
                        for &[lo,hi] in spans.slice() {
                            let points=match side {
                                0=>[[a,d,lo],[a,c,lo],[a,c,hi],[a,d,hi]],
                                1=>[[b,c,lo],[b,d,lo],[b,d,hi],[b,c,hi]],
                                2=>[[a,c,lo],[b,c,lo],[b,c,hi],[a,c,hi]],
                                _=>[[b,d,lo],[a,d,lo],[a,d,hi],[b,d,hi]],
                            };
                            m.quad(points)?;
                        }
                    }
                    start=end;spans=next;
                }
            }
        }
        Ok(m)
    }
}
impl Mesh {
    fn quad(&mut self, p: [[f64; 3]; 4]) -> Result<(), String> {
        if self.positions.len() / 3 + 4 > 8_000_000 {
            return Err("Stock display mesh exceeds vertex budget; use a coarser grid".into());
        }
        let i = (self.positions.len() / 3) as u32;
        for v in p {
            for x in v {
                self.positions.push(x as f32);
            }
        }
        self.indices.extend([i, i + 1, i + 2, i, i + 2, i + 3]);
        Ok(())
    }
    fn horizontal(&mut self, a: f64, c: f64, b: f64, d: f64, [lo, hi]: Span) -> Result<(), String> {
        self.quad([[a, c, hi], [b, c, hi], [b, d, hi], [a, d, hi]])?;
        self.quad([[a, d, lo], [b, d, lo], [b, c, lo], [a, c, lo]])
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn spec(cell: f64) -> Spec {
        Spec {
            size: [10., 8., 6.],
            center: [0., 0., -3.],
            cell,
        }
    }
    fn cutter() -> FlatEnd {
        FlatEnd {
            radius: 2.,
            length: 20.,
        }
    }
    fn signed(m: &Mesh) -> f64 {
        m.indices
            .chunks_exact(3)
            .map(|t| {
                let v = |id: u32| {
                    let i = id as usize * 3;
                    [
                        m.positions[i] as f64,
                        m.positions[i + 1] as f64,
                        m.positions[i + 2] as f64,
                    ]
                };
                let a = v(t[0]);
                let b = v(t[1]);
                let c = v(t[2]);
                (a[0] * (b[1] * c[2] - b[2] * c[1])
                    + a[1] * (b[2] * c[0] - b[0] * c[2])
                    + a[2] * (b[0] * c[1] - b[1] * c[0]))
                    / 6.
            })
            .sum()
    }
    #[test]
    fn coplanar_walls_merge_without_changing_volume_or_surface_area() {
        let mut stock=Stock::new(Spec {size:[10.,8.,6.],center:[0.,0.,-3.],cell:0.25},vec![]).unwrap();
        let blank=stock.mesh(&||false).unwrap();
        assert_eq!(blank.positions.len()/3,24,"one tile rectangular blank needs six quads");
        stock.cut_line([-6.,0.,-2.],[6.,0.,-2.],FlatEnd{radius:2.,length:20.},&||false).unwrap();
        let mesh=stock.mesh(&||false).unwrap();
        assert!((signed(&mesh)-mesh.after).abs()<1e-5);
        let mut expected=0.;
        for y in 0..stock.ny {for x in 0..stock.nx {
            let own=stock.intervals(x,y);
            expected+=2.*own.len() as f64*stock.dx*stock.dy;
            for (nx,ny,width) in [(x as isize-1,y as isize,stock.dy),(x as isize+1,y as isize,stock.dy),(x as isize,y as isize-1,stock.dx),(x as isize,y as isize+1,stock.dx)] {
                let other=if nx<0||ny<0 {vec![]} else {stock.intervals(nx as usize,ny as usize)};
                let mut wall=own.clone();for span in other {wall=subtract(&wall,span);}
                expected+=wall.iter().map(|s|(s[1]-s[0])*width).sum::<f64>();
            }
        }}
        let area: f64=mesh.indices.chunks_exact(3).map(|t|{
            let v=|id:u32|{let i=id as usize*3;[mesh.positions[i] as f64,mesh.positions[i+1] as f64,mesh.positions[i+2] as f64]};
            let a=v(t[0]);let b=v(t[1]);let c=v(t[2]);
            let u=[b[0]-a[0],b[1]-a[1],b[2]-a[2]];let v=[c[0]-a[0],c[1]-a[1],c[2]-a[2]];
            ((u[1]*v[2]-u[2]*v[1]).powi(2)+(u[2]*v[0]-u[0]*v[2]).powi(2)+(u[0]*v[1]-u[1]*v[0]).powi(2)).sqrt()/2.
        }).sum();
        assert!((area-expected).abs()<1e-6,"{area} != {expected}");
    }
    #[test]
    fn tile_deltas_reconstruct_full_mesh_and_reset_reemits_all_tiles() {
        let mut stock = Stock::new(
            Spec {
                size: [192., 192., 20.],
                center: [96., 96., 0.],
                cell: 1.,
            },
            vec![],
        )
        .unwrap();
        stock.seek(0., &|| false).unwrap();
        let initial = stock.mesh_delta(&|| false).unwrap();
        assert_eq!(initial.tiles.len(), 9);
        let mut tiles: BTreeMap<_, _> = initial.tiles.into_iter().collect();
        assert!(stock.mesh_delta(&|| false).unwrap().tiles.is_empty());
        stock
            .cut_line(
                [30., 30., -10.],
                [34., 31., 10.],
                FlatEnd {
                    radius: 3.,
                    length: 30.,
                },
                &|| false,
            )
            .unwrap();
        let delta = stock.mesh_delta(&|| false).unwrap();
        assert!(delta.tiles.len() < 9);
        for (id, m) in delta.tiles {
            tiles.insert(id, m);
        }
        stock
            .cut_line(
                [30., 30., -10.],
                [34., 31., 10.],
                FlatEnd {
                    radius: 3.,
                    length: 30.,
                },
                &|| false,
            )
            .unwrap();
        assert!(stock.mesh_delta(&|| false).unwrap().tiles.is_empty());
        let full = stock.mesh(&|| false).unwrap();
        let mut positions = vec![];
        let mut indices = vec![];
        for m in tiles.values() {
            let base = (positions.len() / 3) as u32;
            positions.extend_from_slice(&m.positions);
            indices.extend(m.indices.iter().map(|i| i + base));
        }
        assert_eq!(full.positions, positions);
        assert_eq!(full.indices, indices);
        stock.reset();
        stock.seek(0., &|| false).unwrap();
        assert_eq!(stock.mesh_delta(&|| false).unwrap().tiles.len(), 9);
    }
    #[test]
    fn primitive_helix_is_independent_of_seek_partition_and_rewind() {
        let make = || {
            let mut s = Stock::new(
                Spec {
                    size: [12., 12., 10.],
                    center: [0.; 3],
                    cell: 0.15,
                },
                vec![],
            )
            .unwrap();
            s.set_primitives(vec![Primitive {
                start_time: 1.,
                end_time: 5.,
                start: [3., 0., 1.],
                end: [3., 0., -3.],
                tool: 1,
                radius: 1.,
                cut_length: 10.,
                arc: Some(Arc {
                    center: [0., 0.],
                    sweep: std::f64::consts::TAU,
                }),
            }])
            .unwrap();
            s
        };
        let mut one = make();
        one.seek(5., &|| false).unwrap();
        let mut streamed = make();
        for i in 0..=137 {
            streamed.seek(5. * i as f64 / 137., &|| false).unwrap();
        }
        for y in 0..one.ny {
            for x in 0..one.nx {
                let a = one.intervals(x, y);
                let b = streamed.intervals(x, y);
                assert_eq!(a.len(), b.len());
                for (a, b) in a.iter().zip(b) {
                    assert!((a[0] - b[0]).abs() < 1e-10 && (a[1] - b[1]).abs() < 1e-10);
                }
            }
        }
        streamed.seek(2.5, &|| false).unwrap();
        let mut partial = make();
        partial.seek(2.5, &|| false).unwrap();
        assert!(
            (streamed.mesh(&|| false).unwrap().after - partial.mesh(&|| false).unwrap().after)
                .abs()
                < 1e-8
        );
        assert_eq!(streamed.path_tolerance(), Some(0.005));
    }
    #[test]
    fn malformed_or_overlapping_primitives_are_rejected() {
        let mut s = Stock::new(
            Spec {
                size: [4.; 3],
                center: [0.; 3],
                cell: 0.1,
            },
            vec![],
        )
        .unwrap();
        let p = Primitive {
            start_time: 0.,
            end_time: 1.,
            start: [1., 0., 0.],
            end: [1., 0., -1.],
            tool: 1,
            radius: 1.,
            cut_length: 2.,
            arc: Some(Arc {
                center: [0., 0.],
                sweep: std::f64::consts::PI,
            }),
        };
        assert!(s.set_primitives(vec![p.clone()]).is_err());
        let mut p = p;
        p.arc = None;
        assert!(s.set_primitives(vec![p.clone(), p]).is_err());
    }
    #[test]
    fn cached_mesh_matches_full_rebuild_after_boundary_cuts_and_reset() {
        let mut stock = Stock::new(
            Spec {
                size: [150., 140., 20.],
                center: [75., 70., 0.],
                cell: 1.,
            },
            vec![],
        )
        .unwrap();
        let cutter = FlatEnd {
            radius: 5.,
            length: 4.,
        };
        stock.mesh(&|| false).unwrap();
        for (a, b) in [
            ([60., 60., -3.], [70., 70., -2.]),
            ([125., 125., -10.], [135., 132., 2.]),
            ([64., 0., -5.], [64., 140., -5.]),
        ] {
            stock.cut_line(a, b, cutter, &|| false).unwrap();
            let cached = stock.mesh(&|| false).unwrap();
            stock
                .mesh_cache
                .borrow_mut()
                .iter_mut()
                .for_each(|m| *m = None);
            let rebuilt = stock.mesh(&|| false).unwrap();
            assert_eq!(cached.positions, rebuilt.positions);
            assert_eq!(cached.indices, rebuilt.indices);
            assert_eq!(cached.after, rebuilt.after);
        }
        stock.reset();
        let mesh = stock.mesh(&|| false).unwrap();
        assert!((mesh.after - mesh.before).abs() < 1e-8);
    }

    #[test]
    #[ignore = "manual streaming benchmark with saved controller samples"]
    fn streaming_mesh_benchmark() {
        let samples: Vec<Sample> = serde_json::from_slice(
            &std::fs::read("../../imports/material-example-samples.json").unwrap(),
        )
        .unwrap();
        let cell: f64 = std::env::var("VMILL_STOCK_BENCH_CELL")
            .unwrap_or("0.15".into())
            .parse()
            .unwrap();
        let end = samples.last().unwrap().time;
        for cached in [false, true] {
            let mut stock = Stock::new(
                Spec {
                    size: [80., 60., 20.],
                    center: [0., 0., -10.],
                    cell,
                },
                samples.clone(),
            )
            .unwrap();
            let start = std::time::Instant::now();
            let mut mesh_seconds = 0.;
            let mut bytes = 0usize;
            for i in 0..=220 {
                stock.seek(end * i as f64 / 220., &|| false).unwrap();
                if !cached {
                    stock
                        .mesh_cache
                        .borrow_mut()
                        .iter_mut()
                        .for_each(|m| *m = None);
                }
                let m = std::time::Instant::now();
                if cached {
                    let delta = stock.mesh_delta(&|| false).unwrap();
                    bytes += 80
                        + delta
                            .tiles
                            .iter()
                            .map(|(_, m)| 16 + 4 * (m.positions.len() + m.indices.len()))
                            .sum::<usize>();
                } else {
                    let mesh = stock.mesh(&|| false).unwrap();
                    bytes += 80 + 4 * (mesh.positions.len() + mesh.indices.len());
                }
                mesh_seconds += m.elapsed().as_secs_f64();
            }
            println!(
                "delta={cached} updates=221 total_seconds={:.3} mesh_seconds={mesh_seconds:.3} bytes={bytes}",
                start.elapsed().as_secs_f64()
            );
        }
    }

    #[test]
    fn facing_volume_mesh_and_uniform_tiles_agree() {
        let mut s = Stock::new(spec(0.01), vec![]).unwrap();
        s.cut_line(
            [0., 0., -2.],
            [0., 0., -2.],
            FlatEnd {
                radius: 100.,
                length: 20.,
            },
            &|| false,
        )
        .unwrap();
        let m = s.mesh(&|| false).unwrap();
        assert!((m.after - 320.).abs() < 1e-8);
        assert!((signed(&m) - m.after).abs() < 0.001);
        assert!(s.allocated_bytes() < 100_000);
    }
    #[test]
    fn finite_cutter_creates_two_intervals_instead_of_erasing_the_roof() {
        let mut s = Stock::new(spec(0.1), vec![]).unwrap();
        s.cut_line(
            [-6., 0., -4.],
            [6., 0., -4.],
            FlatEnd {
                radius: 1.,
                length: 2.,
            },
            &|| false,
        )
        .unwrap();
        assert_eq!(s.intervals(50, 40), vec![[-6., -4.], [-2., 0.]]);
        let m = s.mesh(&|| false).unwrap();
        assert!((m.after - 440.).abs() < 1e-6);
        assert!((signed(&m) - m.after).abs() < 0.001);
    }
    #[test]
    fn local_ramp_contact_does_not_flatten_the_whole_path() {
        let mut s = Stock::new(spec(0.1), vec![]).unwrap();
        s.cut_line([-5., 0., 0.], [5., 0., -5.], cutter(), &|| false)
            .unwrap();
        let left = s.intervals(10, 40)[0][1];
        let right = s.intervals(90, 40)[0][1];
        assert!(left > right && left > -2. && right < -4.);
        let m = s.mesh(&|| false).unwrap();
        assert!((signed(&m) - m.after).abs() < 0.001);
    }
    #[test]
    fn cylinder_hole_converges_towards_analytic_volume() {
        let expected = std::f64::consts::PI * 4. * 6.;
        let mut errors = vec![];
        for cell in [0.2, 0.01] {
            let mut s = Stock::new(spec(cell), vec![]).unwrap();
            s.cut_line([0., 0., 2.], [0., 0., -8.], cutter(), &|| false)
                .unwrap();
            let m = s.mesh(&|| false).unwrap();
            errors.push((m.before - m.after - expected).abs());
            assert!(s.intervals(s.nx / 2, s.ny / 2).is_empty());
            assert!((signed(&m) - m.after).abs() < 0.002);
        }
        assert!(errors[1] < errors[0] && errors[1] < 0.03, "{:?}", errors);
    }
    #[test]
    fn sampled_playback_rewinds_and_does_not_cut_rapids() {
        let sample = |time, tip, motion| Sample {
            time,
            tip,
            motion,
            tool: 1,
            radius: 2.,
            cut_length: 20.,
        };
        let samples = vec![
            sample(0., [-6., 0., -2.], 1),
            sample(1., [6., 0., -2.], 1),
            sample(2., [-6., 0., -4.], 0),
        ];
        let mut s = Stock::new(spec(0.1), samples).unwrap();
        s.seek(0.5, &|| false).unwrap();
        let partial = s.mesh(&|| false).unwrap();
        s.seek(2., &|| false).unwrap();
        let end = s.mesh(&|| false).unwrap();
        assert!(partial.after > end.after);
        s.seek(0.5, &|| false).unwrap();
        assert_eq!(s.mesh(&|| false).unwrap().positions, partial.positions);
    }
    #[test]
    fn tiled_results_match_independent_per_column_sweeps_across_tile_boundaries() {
        let mut stock = Stock::new(spec(0.1), vec![]).unwrap();
        let mut reference = vec![vec![[-6., 0.]]; stock.nx * stock.ny];
        let mut seed = 719u32;
        let mut random = || {
            seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
            seed as f64 / u32::MAX as f64
        };
        for trial in 0..35 {
            let a = [random() * 16. - 8., random() * 14. - 7., random() * 9. - 7.];
            let mut b = [random() * 16. - 8., random() * 14. - 7., random() * 9. - 7.];
            if trial % 3 == 0 {
                b[2] = a[2];
            }
            let cutter = FlatEnd {
                radius: 0.1 + random() * 3.,
                length: 0.2 + random() * 8.,
            };
            stock.cut_line(a, b, cutter, &|| false).unwrap();
            let vx = b[0] - a[0];
            let vy = b[1] - a[1];
            let d = vx * vx + vy * vy;
            for y in 0..stock.ny {
                for x in 0..stock.nx {
                    let px = stock.x0 + (x as f64 + 0.5) * stock.dx;
                    let py = stock.y0 + (y as f64 + 0.5) * stock.dy;
                    let q = if d > 0. {
                        ((px - a[0]) * vx + (py - a[1]) * vy) / d
                    } else {
                        0.
                    };
                    let perpendicular = (px - a[0] - vx * q).powi(2) + (py - a[1] - vy * q).powi(2);
                    let mut interval = None;
                    if perpendicular <= cutter.radius * cutter.radius {
                        let half = if d > 0. {
                            ((cutter.radius * cutter.radius - perpendicular) / d)
                                .max(0.)
                                .sqrt()
                        } else {
                            f64::INFINITY
                        };
                        let enter = (q - half).max(0.);
                        let exit = (q + half).min(1.);
                        if enter <= exit {
                            let z1 = a[2] + (b[2] - a[2]) * enter;
                            let z2 = a[2] + (b[2] - a[2]) * exit;
                            interval = Some([z1.min(z2), z1.max(z2) + cutter.length]);
                        }
                    }
                    let k = y * stock.nx + x;
                    if let Some(cut) = interval {
                        reference[k] = subtract(&reference[k], cut);
                    }
                    let got = stock.intervals(x, y);
                    assert_eq!(got.len(), reference[k].len(), "trial {trial}, {x},{y}");
                    for (a, b) in got.iter().zip(&reference[k]) {
                        for i in 0..2 {
                            assert!(
                                (a[i] - b[i]).abs() < 1e-10,
                                "trial {trial}, {x},{y}: {a:?} {b:?}"
                            );
                        }
                    }
                }
            }
        }
        let mesh = stock.mesh(&|| false).unwrap();
        assert!((signed(&mesh) - mesh.after).abs() < 0.002);
    }
    #[test]
    fn compact_transport_omits_only_canonical_quad_indices() {
        let stock=Stock::new(spec(0.1),vec![]).unwrap();let m=stock.mesh_delta(&||false).unwrap();
        let old=m.encode_packet(1.,2.,None);let compact=m.encode_compact_packet(1.,2.,None);
        let omitted:usize=m.tiles.iter().map(|(_,m)|4*m.indices.len()).sum();
        assert_eq!(old.len()-compact.len(),omitted);
        assert_eq!(u32::from_le_bytes(compact[4..8].try_into().unwrap()),3);
        let mut at=80;
        for (id,m) in &m.tiles {
            assert_eq!(u32::from_le_bytes(compact[at..at+4].try_into().unwrap()) as usize,*id);
            assert_eq!(u32::from_le_bytes(compact[at+12..at+16].try_into().unwrap()),1);
            at+=16;
            for v in &m.positions {assert_eq!(f32::from_le_bytes(compact[at..at+4].try_into().unwrap()),*v);at+=4;}
        }
        assert_eq!(at,compact.len());
        let mut generic=m;generic.tiles[0].1.indices.swap(0,1);
        let packet=generic.encode_compact_packet(0.,0.,None);
        assert_eq!(u32::from_le_bytes(packet[92..96].try_into().unwrap()),0);
    }
    #[test]
    fn inline_wall_spans_match_generic_subtraction() {
        let cases:Vec<Vec<Span>>=vec![vec![],vec![[-10.,0.]],vec![[-8.,-3.]],vec![[-6.,2.]],vec![[0.,3.]],vec![[-10.,-8.],[-5.,-2.],[0.,3.]]];
        for own in &cases {for other in &cases {
            let mut reference=own.clone();for &cut in other {reference=subtract(&reference,cut);}
            // Construct borrowed multi-span columns locally to preserve lifetimes.
            let a=match own.len(){0=>Column::Empty,1=>Column::One(own[0]),_=>Column::Many(own)};
            let b=match other.len(){0=>Column::Empty,1=>Column::One(other[0]),_=>Column::Many(other)};
            assert_eq!(WallSpans::exposed(a,b).slice(),reference.as_slice());
        }}
    }
    #[test]
    fn interior_cuts_do_not_rebuild_unaffected_neighbors() {
        let mut stock=Stock::new(Spec{size:[32.,32.,10.],center:[16.,16.,-5.],cell:0.125},vec![]).unwrap();
        assert_eq!(stock.mesh_delta(&||false).unwrap().tiles.len(),16);
        let cutter=FlatEnd{radius:0.3,length:20.};
        stock.cut_line([4.,4.,-2.],[4.5,4.,-2.],cutter,&||false).unwrap();
        let ids:Vec<_>=stock.mesh_delta(&||false).unwrap().tiles.into_iter().map(|(id,_)|id).collect();
        assert_eq!(ids,vec![0]);
        stock.cut_line([7.95,4.,-4.],[8.05,4.,-4.],cutter,&||false).unwrap();
        let ids:Vec<_>=stock.mesh_delta(&||false).unwrap().tiles.into_iter().map(|(id,_)|id).collect();
        assert_eq!(ids,vec![0,1]);
        stock.cut_line([7.95,4.,-4.],[8.05,4.,-4.],cutter,&||false).unwrap();
        assert!(stock.mesh_delta(&||false).unwrap().tiles.is_empty());
    }
    #[test]
    fn explicit_arc_tolerance_converges_on_a_known_circular_pocket() {
        let mut stock = Stock::new(spec(0.01), vec![]).unwrap();
        stock
            .cut_arc_xy(
                [1., 0., -6.],
                [0., 0.],
                -6.,
                std::f64::consts::TAU,
                FlatEnd {
                    radius: 1.5,
                    length: 20.,
                },
                0.00001,
                &|| false,
            )
            .unwrap();
        let mesh = stock.mesh(&|| false).unwrap();
        let expected = std::f64::consts::PI * 2.5f64.powi(2) * 6.;
        assert!(
            (mesh.before - mesh.after - expected).abs() < 0.03,
            "{} expected {}",
            mesh.before - mesh.after,
            expected
        );
    }

    #[test]
    fn arc_refinement_is_geometric_and_invalid_inputs_fail() {
        let mut s = Stock::new(spec(0.05), vec![]).unwrap();
        s.cut_arc_xy(
            [1., 0., 0.],
            [0., 0.],
            -6.,
            std::f64::consts::TAU,
            FlatEnd {
                radius: 1.5,
                length: 20.,
            },
            0.001,
            &|| false,
        )
        .unwrap();
        assert!(s.mesh(&|| false).unwrap().after < 480.);
        assert!(s
            .cut_arc_xy([0., 0., 0.], [0., 0.], -1., 1., cutter(), 0., &|| false)
            .is_err());
        assert!(Stock::new(spec(0.00001), vec![]).is_err());
        assert!(s.cut_line([0.; 3], [1.; 3], cutter(), &|| true).is_err());
    }
}
