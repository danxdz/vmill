import test from 'node:test';
import assert from 'node:assert/strict';
import {backupProgramFiles,readBackupFiles} from '../apps/desktop/src/shared/backupPrograms.mjs';
test('workpiece scope preserves local programs and common cycles without borrowing other workpieces',()=>{
 const files={'B/wks.dir/A.WPD/1_0.MPF':'G1 X1','B/wks.dir/B.WPD/1_0.MPF':'G1 X2','B/CMA.DIR/SAFE.SPF':'M17','B/wks.dir/A.WPD/SAFE.SPF':'G1 Z3','B/wks.dir/B.WPD/OTHER.SPF':'M30','B/wks.dir/A.WPD/Index.ini':'ZMW_2=-9999'};
 const before=JSON.stringify(files),out=backupProgramFiles(files,'B/wks.dir/A.WPD/1_0.MPF');
 assert.deepEqual({...out},{'1_0.MPF':'G1 X1','SAFE.SPF':'G1 Z3'});assert.equal(JSON.stringify(files),before);
 assert.throws(()=>backupProgramFiles(files),/Ambiguous/);
});
test('conflicting cycles fail explicitly; identical duplicates and flat setups work',()=>{
 assert.throws(()=>backupProgramFiles({'A.WPD/A.MPF':'M30','one/CMA.DIR/F.SPF':'M17','two/CMA.DIR/F.SPF':'M30'},'A.WPD/A.MPF'),/Ambiguous/);
 assert.deepEqual({...backupProgramFiles({'a.spf':'M17','common/A.SPF':'M17'})},{'A.SPF':'M17'});
 assert.throws(()=>backupProgramFiles({},'missing.MPF'),/missing/);
});
test('selected workpiece cycles precede user, manufacturer and standard cycle directories',()=>{
 const files={'A.WPD/A.MPF':'M30','CST.DIR/F.SPF':'standard','CMA.DIR/F.SPF':'manufacturer','CUS.DIR/G.SPF':'user','CMA.DIR/G.SPF':'manufacturer'};
 assert.equal(backupProgramFiles(files,'A.WPD/A.MPF')['F.SPF'],'manufacturer');
 assert.equal(backupProgramFiles(files,'A.WPD/A.MPF')['G.SPF'],'user');
 files['A.WPD/F.SPF']='local';assert.equal(backupProgramFiles(files,'A.WPD/A.MPF')['F.SPF'],'local');
});
test('folder reader retains repeated basenames in distinct paths and skips unsupported/binary content',async()=>{
 const f=(path,text)=>({name:path.split('/').at(-1),webkitRelativePath:path,size:text.length,text:async()=>text});
 const result=await readBackupFiles([f('A.WPD/1_0.MPF','\uFEFFM30'),f('B.WPD/1_0.MPF','M2'),f('B.arc','data'),f('binary.TXT','a\0b')]);
 assert.equal(result.files['A.WPD/1_0.MPF'],'M30');assert.equal(result.files['B.WPD/1_0.MPF'],'M2');assert.equal(result.skipped,2);
 await assert.rejects(readBackupFiles([f('A.MPF','M2'),f('a.mpf','M30')]),/Duplicate backup path/);
});
