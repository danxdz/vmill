import csv
import io
import math
import os
import re
import tempfile
import sys
from decimal import Decimal, InvalidOperation, localcontext
from dataclasses import dataclass, replace as dc_replace
from pathlib import Path
from typing import List, Optional, Tuple, Union

APP_TITLE = "Générateur SPC Vision — Fusion v10.3"
CAP_VERSION = "7.8.2.4"
CAP_FIELD_COUNT = 77

# Profil validé par aller-retour : Python -> SPC Vision -> réexport SPC.
CP = 1.660
CPK = 1.330
ACTION_FACTOR = 4.0
I_MAX_DIVISOR = 3.0
ALPHA_BETA_DIVISOR_OBSERVED = 1.649
UNIT = "mm"
CRITICALITY = "Non critique"
EXPORT_ENCODING = "utf-16"

# Positions 0-based des 77 champs CAP.
IDX_LABEL = 0
IDX_COMMENT = 1
IDX_PN = 2
IDX_TYPE = 10
IDX_ATTR_CODE = 12
IDX_ATTR_ZERO = 13
IDX_UNIT = 14
IDX_CRITICALITY = 15
IDX_CP_1 = 16
IDX_CPK = 17
IDX_MODE = 18
IDX_ZERO_6 = 19
IDX_LIT = 20
IDX_LST = 21
IDX_TARGET = 22
IDX_LIC_1 = 23
IDX_LSC_1 = 24
IDX_LIA = 25
IDX_LSA = 26
IDX_LIC_2 = 27
IDX_LSC_2 = 28
IDX_LIT_2 = 29
IDX_LST_2 = 30
IDX_FLAG_1 = 36
IDX_CP_2 = 37
IDX_ZERO_1 = 38
IDX_ZERO_2 = 59
IDX_I_MAX = 60
IDX_RISQUE_ALPHA = 63
IDX_RISQUE_BETA = 64
IDX_LIMITE_ALPHA = 65
IDX_LIMITE_BETA = 66
IDX_LIC_ELARGIE = 67
IDX_LSC_ELARGIE = 68
IDX_FLAG_2 = 69
IDX_INDEX = 71
IDX_FLAG_3 = 73

COMMON_COMMENTS = [
    "Contrôle diamètre",
    "Contrôle longueur",
    "Contrôle profondeur",
    "Contrôle épaisseur",
    "Contrôle position",
    "Contrôle visuel",
    "Trace / Rayure / défaut",
    "Absence de chocs, rayures, défauts",
]


class InputError(ValueError):
    pass


@dataclass
class VariableCharacteristic:
    nominal: float
    tol_min: float
    tol_max: float
    comment: str = ""
    label: str = ""
    target_override: Optional[float] = None
    # CAP field 14. "mm" for sizes; "°" (decimal degrees) for angles.
    unit: str = UNIT


@dataclass
class AttributeCharacteristic:
    label: str
    comment: str = ""
    # Deux structures A ont été observées dans des exports authentiques.
    # control = 0.1988 / 0.8012 ; limits = 0 / 1 pour les limites élargies.
    aux_mode: str = "control"


@dataclass(frozen=True)
class ImportedCharacteristic:
    # Never infer a nominal or recompute limits from a CAP label.
    fields: Tuple[str, ...]

    @property
    def label(self):
        return self.fields[IDX_LABEL]

    @property
    def comment(self):
        return self.fields[IDX_COMMENT]


Characteristic = Union[VariableCharacteristic, AttributeCharacteristic, ImportedCharacteristic]


@dataclass
class Calculation:
    lit: float
    lst: float
    midpoint: float
    target: float
    half_range: float
    lic: float
    lsc: float
    lia: float
    lsa: float
    i_max: float
    limite_alpha_beta: float


@dataclass
class CAPRecord:
    fields: List[str]
    source_line: int
    raw_field_count: int
    normalized_extra_label_fields: int = 0
    warnings: Optional[List[str]] = None

    @property
    def kind(self) -> str:
        return self.fields[IDX_TYPE] if len(self.fields) > IDX_TYPE else "?"

    @property
    def label(self) -> str:
        return self.fields[IDX_LABEL] if self.fields else ""


@dataclass
class CAPDocument:
    version: str
    records: List[CAPRecord]
    encoding: str
    path: str = ""
    original_bytes: Optional[bytes] = None


def parse_number(value: str, name: str = "valeur") -> Decimal:
    text = value.strip().replace(",", ".").replace("−", "-")
    # No internal spaces, thousands separators, underscores, NaN or Infinity.
    if not re.fullmatch(r"[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?", text):
        raise InputError(f"{name} invalide : {value!r}")
    try:
        result = Decimal(text)
    except InvalidOperation as exc:
        raise InputError(f"{name} invalide : {value!r}") from exc
    if not result.is_finite() or (result and abs(result.adjusted()) > 100):
        raise InputError(f"{name} non finie ou hors plage numérique de sécurité.")
    if len(result.as_tuple().digits) > 100:
        raise InputError(f"{name} : trop de chiffres significatifs.")
    return result


def as_decimal(value, name="valeur") -> Decimal:
    return parse_number(str(value), name)


def clean_cap_text(value: str) -> str:
    # Reject separators/control characters instead of silently changing engineering labels.
    if ";" in value or any(ord(c) < 32 or ord(c) == 127 or c in "\u0085\u2028\u2029" for c in value):
        raise InputError("Texte CAP invalide : séparateur ';' ou caractère de contrôle.")
    return value.strip()


def compact(value, decimals: int = 6) -> str:
    # Lossless display/edit of decimal inputs; decimals is retained for API compatibility.
    d = as_decimal(value)
    if not d:
        return "0"
    text = format(d, "f")
    return text.rstrip("0").rstrip(".") if "." in text else text


def decimal_text(value, digits):
    text = f"{value:.{digits}f}"
    return text[1:] if text.startswith("-") and Decimal(text) == 0 else text


def auto_label(item: VariableCharacteristic) -> str:
    n = compact(item.nominal)
    if as_decimal(item.tol_min) == -as_decimal(item.tol_max):
        return f"{n} +- {compact(abs(item.tol_max))}"
    return f"{n} {compact(item.tol_min)} / {compact(item.tol_max)}"


def tolerance_text(item: VariableCharacteristic) -> str:
    if as_decimal(item.tol_min) == -as_decimal(item.tol_max):
        return f"±{compact(abs(item.tol_max))}"
    return f"{compact(item.tol_min)}/{compact(item.tol_max)}"


def parse_tolerance(value: str) -> Tuple[float, float]:
    """Accepte : ±0,10 | +-0.10 | -0,10/0 | 0/+0,05 | -0.1:0 | -0.1;0"""
    raw = value.strip().replace("−", "-")
    if not raw:
        raise InputError("Tolérance vide.")

    normalized = raw.replace(",", ".")
    if normalized.startswith("±"):
        v = parse_number(normalized[1:], "tolérance")
        if v <= 0:
            raise InputError("La tolérance symétrique doit être positive.")
        return -v, v
    if normalized.startswith("+-"):
        v = parse_number(normalized[2:], "tolérance")
        if v <= 0:
            raise InputError("La tolérance symétrique doit être positive.")
        return -v, v

    for sep in ("/", ":", ";"):
        if sep in normalized:
            left, right = normalized.split(sep, 1)
            tmin = parse_number(left, "tolérance min")
            tmax = parse_number(right, "tolérance max")
            if tmax <= tmin:
                raise InputError("La tolérance max doit être > à la tolérance min.")
            return tmin, tmax

    raise InputError("Tolérance attendue : ±0,10, -0,10/0 ou 0/+0,05.")


def calculate(item: VariableCharacteristic) -> Calculation:
    with localcontext() as ctx:
        ctx.prec = 220
        nominal = as_decimal(item.nominal, "Nominal")
        tmin = as_decimal(item.tol_min, "Tolérance min")
        tmax = as_decimal(item.tol_max, "Tolérance max")
        lit, lst = nominal + tmin, nominal + tmax
        if lst <= lit:
            raise InputError("Plage de tolérance invalide.")
        half_range = (lst - lit) / 2
        midpoint = (lit + lst) / 2
        target = as_decimal(item.target_override, "Cible") if item.target_override is not None else midpoint
        if not lit <= target <= lst:
            raise InputError("Cible hors des limites de spécification LIT/LST (profil v10).")
        control_offset = half_range / Decimal(str(CP))
        action_offset = half_range * Decimal(str(ACTION_FACTOR))
        c = Calculation(lit, lst, midpoint, target, half_range,
            target - control_offset, target + control_offset,
            target - action_offset, target + action_offset,
            half_range / Decimal(str(I_MAX_DIVISOR)),
            half_range / Decimal(str(ALPHA_BETA_DIVISOR_OBSERVED)))
        # Do not silently export collapsed intervals at the known CAP precision.
        for a,b,name in ((c.lit,c.lst,"LIT/LST"),(c.lic,c.lsc,"LIC/LSC"),(c.lia,c.lsa,"LIA/LSA")):
            if Decimal(decimal_text(a,4)) >= Decimal(decimal_text(b,4)):
                raise InputError(f"{name} confondues à la précision CAP (4 décimales).")
        if Decimal(decimal_text(c.i_max,6)) <= 0 or Decimal(decimal_text(c.limite_alpha_beta,4)) <= 0:
            raise InputError("Tolérance trop petite pour le profil CAP actuel.")
        return c


def native_normal_reference(lit, lst, cp, subgroup_size=1):
    """StatToolsID.dll CalcLimTC_Normale (static IL, method 0x06000053).

    This is a separate reference, not a replacement for ConfSPC's CAP profile.
    The native method centers on (LIT+LST)/2 and uses nTailleEch and CpObj.
    """
    with localcontext() as ctx:
        ctx.prec = 100
        lit, lst, cp = (as_decimal(v) for v in (lit, lst, cp))
        if lst <= lit or cp <= 0 or not isinstance(subgroup_size,int) or isinstance(subgroup_size,bool) or subgroup_size < 1:
            raise InputError("Paramètres de référence normale invalides.")
        target = (lit+lst)/2
        width = lst-lit
        control = 3/Decimal(subgroup_size).sqrt()*width/(6*cp)
        aberration = 2*width
        return {"target":target,"lic":target-control,"lsc":target+control,"lia":target-aberration,"lsa":target+aberration}


def base_fields() -> List[str]:
    return [""] * CAP_FIELD_COUNT


def build_variable_record(item: VariableCharacteristic, pn: str, index: int) -> List[str]:
    c = calculate(item)
    f = base_fields()
    f[IDX_LABEL] = clean_cap_text(item.label) if item.label else auto_label(item)
    f[IDX_COMMENT] = clean_cap_text(item.comment)
    f[IDX_PN] = clean_cap_text(pn)
    f[IDX_TYPE] = "V"
    f[IDX_ATTR_CODE] = "0"
    f[IDX_ATTR_ZERO] = "0"
    f[IDX_UNIT] = clean_cap_text(getattr(item, "unit", UNIT) or UNIT)
    f[IDX_CRITICALITY] = CRITICALITY
    f[IDX_CP_1] = f"{CP:.3f}"
    f[IDX_CPK] = f"{CPK:.3f}"
    f[IDX_MODE] = "2"
    f[IDX_ZERO_6] = "0.000000"

    f[IDX_LIT] = decimal_text(c.lit, 4)
    f[IDX_LST] = decimal_text(c.lst, 4)
    f[IDX_TARGET] = decimal_text(c.target, 4)
    f[IDX_LIC_1] = decimal_text(c.lic, 4)
    f[IDX_LSC_1] = decimal_text(c.lsc, 4)
    f[IDX_LIA] = decimal_text(c.lia, 4)
    f[IDX_LSA] = decimal_text(c.lsa, 4)
    f[IDX_LIC_2] = decimal_text(c.lic, 4)
    f[IDX_LSC_2] = decimal_text(c.lsc, 4)
    f[IDX_LIT_2] = decimal_text(c.lit, 4)
    f[IDX_LST_2] = decimal_text(c.lst, 4)

    for idx in (31, 32, 33, 34):
        f[idx] = "0"
    f[IDX_FLAG_1] = "1"
    f[IDX_CP_2] = f"{CP:.6f}"
    f[IDX_ZERO_1] = "0"
    f[IDX_ZERO_2] = "0"
    f[IDX_I_MAX] = decimal_text(c.i_max, 6)
    f[IDX_RISQUE_ALPHA] = "0.002700"
    f[IDX_RISQUE_BETA] = "0.300000"
    f[IDX_LIMITE_ALPHA] = decimal_text(c.limite_alpha_beta, 4)
    f[IDX_LIMITE_BETA] = decimal_text(c.limite_alpha_beta, 4)
    f[IDX_LIC_ELARGIE] = decimal_text(c.lic, 4)
    f[IDX_LSC_ELARGIE] = decimal_text(c.lsc, 4)
    f[IDX_FLAG_2] = "1"
    f[IDX_INDEX] = str(index)
    f[IDX_FLAG_3] = "0"
    return f


def build_attribute_record(item: AttributeCharacteristic, pn: str, index: int) -> List[str]:
    if item.aux_mode not in {"control", "limits"}:
        raise InputError("Variante attribut inconnue.")
    f = base_fields()
    f[IDX_LABEL] = clean_cap_text(item.label)
    f[IDX_COMMENT] = clean_cap_text(item.comment)
    f[IDX_PN] = clean_cap_text(pn)
    f[IDX_TYPE] = "A"
    f[IDX_ATTR_CODE] = "-1"
    f[IDX_ATTR_ZERO] = "0"
    f[IDX_UNIT] = ""
    f[IDX_CRITICALITY] = CRITICALITY
    f[IDX_CP_1] = f"{CP:.3f}"
    f[IDX_CPK] = f"{CPK:.3f}"
    f[IDX_MODE] = "2"
    f[IDX_ZERO_6] = "0.000000"

    for idx, value in {
        IDX_LIT: "0.0000", IDX_LST: "1.0000", IDX_TARGET: "0.0000",
        IDX_LIC_1: "0.0000", IDX_LSC_1: "1.0000", IDX_LIA: "0.0000", IDX_LSA: "1.0000",
        IDX_LIC_2: "0.0000", IDX_LSC_2: "1.0000", IDX_LIT_2: "0.0000", IDX_LST_2: "1.0000",
    }.items():
        f[idx] = value

    for idx in (31, 32, 33, 34):
        f[idx] = "0"
    f[IDX_FLAG_1] = "0"
    f[IDX_CP_2] = f"{CP:.6f}"
    f[IDX_ZERO_1] = "0"
    f[IDX_ZERO_2] = "0"
    f[IDX_I_MAX] = "0.166700"
    f[IDX_RISQUE_ALPHA] = "0.002700"
    f[IDX_RISQUE_BETA] = "0.300000"
    f[IDX_LIMITE_ALPHA] = "0.3033"
    f[IDX_LIMITE_BETA] = "0.3033"

    if item.aux_mode == "limits":
        f[IDX_LIC_ELARGIE] = "0.0000"
        f[IDX_LSC_ELARGIE] = "1.0000"
    else:
        f[IDX_LIC_ELARGIE] = "0.1988"
        f[IDX_LSC_ELARGIE] = "0.8012"

    f[IDX_FLAG_2] = "1"
    f[IDX_INDEX] = str(index)
    f[IDX_FLAG_3] = "0"
    return f


def generated_records(items: List[Characteristic], pn: str) -> List[List[str]]:
    pn = clean_cap_text(pn)
    if not pn or not items:
        raise InputError("PN et au moins une caractéristique requis.")
    records = []
    for index, item in enumerate(items, start=1):
        if isinstance(item, VariableCharacteristic):
            fields = build_variable_record(item, pn, index)
        elif isinstance(item, AttributeCharacteristic):
            fields = build_attribute_record(item, pn, index)
        elif isinstance(item, ImportedCharacteristic):
            fields = list(item.fields)
            fields[IDX_PN] = pn
            fields[IDX_INDEX] = str(index)
        else:
            raise InputError("Type de caractéristique inconnu.")
        records.append(fields)
    return records


def build_cap(items: List[Characteristic], pn: str) -> str:
    records = generated_records(items, pn)
    doc = CAPDocument(CAP_VERSION, [CAPRecord(f,i+2,len(f)) for i,f in enumerate(records)], EXPORT_ENCODING)
    report, warnings, errors = verify_cap_document(doc)
    if errors:
        raise InputError(report)
    return "\n".join([f"VERSION = {CAP_VERSION}"] + [";".join(f) for f in records]) + "\n"


def atomic_write(path, data: bytes):
    path = Path(path)
    temp = None
    try:
        with tempfile.NamedTemporaryFile(dir=path.parent, prefix=".spc-", delete=False) as out:
            temp = Path(out.name)
            out.write(data)
            out.flush()
            os.fsync(out.fileno())
        os.replace(temp, path)
    finally:
        if temp is not None and temp.exists():
            temp.unlink()


# -----------------------------------------------------------------------------
# Outils de diagnostic repris de v3 (cachés du flux quotidien).
# -----------------------------------------------------------------------------

def decode_cap(data: bytes):
    if data.startswith((b"\xff\xfe\x00\x00", b"\x00\x00\xfe\xff")):
        raise InputError("UTF-32 non pris en charge.")
    if data.startswith((b"\xff\xfe", b"\xfe\xff")):
        enc = "utf-16"
    elif data.startswith(b"\xef\xbb\xbf"):
        enc = "utf-8-sig"
    elif data[:200].count(b"\x00") > len(data[:200]) // 5:
        sample = data[:200]
        enc = "utf-16-le" if sample[1::2].count(0) >= sample[0::2].count(0) else "utf-16-be"
    else:
        try:
            return data.decode("utf-8"), "utf-8"
        except UnicodeDecodeError:
            enc = "cp1252"
    try:
        return data.decode(enc), enc
    except UnicodeError as exc:
        raise InputError(f"Encodage CAP invalide ({enc}).") from exc


def detect_text_encoding(path: str) -> str:
    return decode_cap(Path(path).read_bytes())[1]


def read_text_auto(path: str) -> Tuple[str, str]:
    return decode_cap(Path(path).read_bytes())


def normalize_cap_fields(raw_fields: List[str]) -> Tuple[List[str], int, List[str]]:
    # A semicolon could belong to any text field. Never guess its original location.
    warnings = []
    if len(raw_fields) != CAP_FIELD_COUNT:
        warnings.append(f"{len(raw_fields)} champs au lieu de {CAP_FIELD_COUNT}; aucune réparation automatique.")
    if len(raw_fields) <= IDX_TYPE or raw_fields[IDX_TYPE] not in {"V", "A"}:
        warnings.append("Type V/A absent au champ 10.")
    return raw_fields[:], 0, warnings


def parse_cap_text(text: str, encoding: str = "inconnu", path: str = "") -> CAPDocument:
    lines = re.split(r"\r\n|\n|\r", text)
    if not lines or not lines[0].strip():
        raise InputError("Fichier CAP vide ou en-tête absent.")
    first = lines[0].lstrip("\ufeff").strip()
    match = re.fullmatch(r"VERSION\s*=\s*(\d+(?:\.\d+)+)", first, re.IGNORECASE)
    if not match:
        raise InputError("En-tête CAP VERSION invalide.")
    records = []
    for line_no, line in enumerate(lines[1:], 2):
        if not line.strip():
            continue
        raw = line.split(";")
        fields, extra, warns = normalize_cap_fields(raw)
        records.append(CAPRecord(fields, line_no, len(raw), extra, warns))
    if not records:
        raise InputError("Aucun enregistrement CAP trouvé.")
    return CAPDocument(match.group(1), records, encoding, path)


def parse_cap_file(path: str) -> CAPDocument:
    data = Path(path).read_bytes()
    text, enc = decode_cap(data)
    doc = parse_cap_text(text, enc, path)
    doc.original_bytes = data
    return doc


def _float_field(fields: List[str], idx: int, name: str) -> float:
    try:
        return parse_number(fields[idx], name)
    except (ValueError, IndexError) as exc:
        raise InputError(f"Champ {idx} ({name}) invalide.") from exc


def close_enough(a: float, b: float, tol: float = 0.00015) -> bool:
    return abs(as_decimal(a) - as_decimal(b)) <= Decimal(str(tol))


def verify_profile_document(doc: CAPDocument) -> Tuple[str, int, int]:
    out: List[str] = [
        f"Fichier : {doc.path or '<mémoire>'}",
        f"Encodage : {doc.encoding}",
        f"Version : {doc.version or 'absente'}",
        f"Enregistrements : {len(doc.records)}",
        "",
    ]
    warnings = 0
    errors = 0

    if doc.version != CAP_VERSION:
        warnings += 1
        out.append(f"⚠ Version attendue {CAP_VERSION}, trouvée {doc.version or 'aucune'}.")
    else:
        out.append(f"✓ Version {CAP_VERSION}")

    expected_index = 1
    v_count = 0
    a_count = 0

    for rec_no, rec in enumerate(doc.records, start=1):
        f = rec.fields
        prefix = f"#{rec_no} ligne {rec.source_line}"
        if len(f) != CAP_FIELD_COUNT:
            errors += 1
            out.append(f"✗ {prefix}: {len(f)} champs (attendu {CAP_FIELD_COUNT}).")
            continue

        kind = f[IDX_TYPE].strip()
        if kind not in {"V", "A"}:
            errors += 1
            out.append(f"✗ {prefix}: type {kind!r} non reconnu.")
            continue

        try:
            rec_index = int(f[IDX_INDEX])
            if rec_index != expected_index:
                warnings += 1
                out.append(f"⚠ {prefix}: ordre {rec_index}, attendu {expected_index}.")
        except ValueError:
            warnings += 1
            out.append(f"⚠ {prefix}: index CAP invalide {f[IDX_INDEX]!r}.")
        expected_index += 1

        if kind == "V":
            v_count += 1
            try:
                lit = _float_field(f, IDX_LIT, "LIT")
                lst = _float_field(f, IDX_LST, "LST")
                target = _float_field(f, IDX_TARGET, "Cible")
                lic = _float_field(f, IDX_LIC_1, "LIC")
                lsc = _float_field(f, IDX_LSC_1, "LSC")
                lia = _float_field(f, IDX_LIA, "LIA")
                lsa = _float_field(f, IDX_LSA, "LSA")
                imax = _float_field(f, IDX_I_MAX, "I Max")
                lim_alpha = _float_field(f, IDX_LIMITE_ALPHA, "Limite Alpha")
                lim_beta = _float_field(f, IDX_LIMITE_BETA, "Limite Béta")
                lic_e = _float_field(f, IDX_LIC_ELARGIE, "LIC Elargie")
                lsc_e = _float_field(f, IDX_LSC_ELARGIE, "LSC Elargie")
            except InputError as exc:
                errors += 1
                out.append(f"✗ {prefix} V {rec.label!r}: {exc}")
                continue

            if lst <= lit:
                errors += 1
                out.append(f"✗ {prefix} V {rec.label!r}: LST <= LIT.")
                continue

            half = (lst - lit) / 2
            expected_lic = target - half / Decimal(str(CP))
            expected_lsc = target + half / Decimal(str(CP))
            expected_lia = target - Decimal(str(ACTION_FACTOR)) * half
            expected_lsa = target + Decimal(str(ACTION_FACTOR)) * half
            expected_imax = half / Decimal(str(I_MAX_DIVISOR))
            expected_ab = half / Decimal(str(ALPHA_BETA_DIVISOR_OBSERVED))

            notes: List[str] = []
            if not (close_enough(lic, expected_lic, 0.00035) and close_enough(lsc, expected_lsc, 0.00035)):
                notes.append("LIC/LSC spécifiques")
            if not (close_enough(lia, expected_lia, 0.00035) and close_enough(lsa, expected_lsa, 0.00035)):
                notes.append("LIA/LSA spécifiques")
            if not close_enough(imax, expected_imax, 0.00015):
                notes.append("I Max spécifique")
            if not (close_enough(lim_alpha, expected_ab, 0.00015) and close_enough(lim_beta, expected_ab, 0.00015)):
                notes.append("Limites Alpha/Béta spécifiques")
            if not (close_enough(lic_e, lic, 0.00015) and close_enough(lsc_e, lsc, 0.00015)):
                notes.append("LIC/LSC élargies spécifiques")

            if notes:
                warnings += 1
                out.append(f"⚠ {prefix} V {rec.label!r}: " + "; ".join(notes) + ".")
            else:
                out.append(f"✓ {prefix} V {rec.label!r}: structure cohérente.")
        else:
            a_count += 1
            expected = {
                IDX_ATTR_CODE: "-1", IDX_ATTR_ZERO: "0", IDX_UNIT: "",
                IDX_LIT: "0.0000", IDX_LST: "1.0000", IDX_TARGET: "0.0000",
                IDX_LIC_1: "0.0000", IDX_LSC_1: "1.0000",
                IDX_LIA: "0.0000", IDX_LSA: "1.0000",
                IDX_FLAG_1: "0", IDX_I_MAX: "0.166700", IDX_FLAG_2: "1",
            }
            bad = [idx for idx, value in expected.items() if f[idx] != value]
            if bad:
                warnings += 1
                out.append(f"⚠ {prefix} A {rec.label!r}: structure différente aux champs {bad}.")
            else:
                out.append(f"✓ {prefix} A {rec.label!r}: structure attribut reconnue.")

    out += [
        "",
        f"Résumé : {v_count} V, {a_count} A, {warnings} avertissement(s), {errors} erreur(s).",
        "Profil v9 : comparaison indicative, pas une validation SPC Vision.",
    ]
    return "\n".join(out), warnings, errors


def verify_cap_document(doc: CAPDocument) -> Tuple[str, int, int]:
    """Strict supported structural rules; profile differences remain advisory."""
    errors, warnings = [], []
    labels, indices = set(), set()
    if doc.version != CAP_VERSION:
        errors.append(f"Version {doc.version!r} non validée (attendu {CAP_VERSION}).")
    if not doc.records:
        errors.append("Aucune caractéristique.")
    for rec in doc.records:
        f = rec.fields
        prefix = f"Ligne {rec.source_line}"
        for warning in rec.warnings or []:
            errors.append(f"{prefix}: {warning}")
        if len(f) != CAP_FIELD_COUNT:
            errors.append(f"{prefix}: nombre de champs invalide.")
            continue
        if any(";" in v or any(ord(c)<32 or ord(c)==127 or c in "\u0085\u2028\u2029" for c in v) for v in f):
            errors.append(f"{prefix}: caractère de séparation/contrôle interdit.")
        pn, label, kind = f[IDX_PN].strip(), f[IDX_LABEL].strip(), f[IDX_TYPE]
        if not pn or not label:
            errors.append(f"{prefix}: PN et label obligatoires.")
        key = (pn.casefold(), label.casefold())
        if key in labels:
            errors.append(f"{prefix}: label dupliqué pour ce PN.")
        labels.add(key)
        try:
            order = int(f[IDX_INDEX])
            if order < 0: raise ValueError()
            key = (pn.casefold(), order)
            if key in indices: errors.append(f"{prefix}: numéro d'ordre dupliqué.")
            indices.add(key)
        except ValueError:
            errors.append(f"{prefix}: numéro d'ordre invalide.")
        if kind not in {"V", "A"}:
            errors.append(f"{prefix}: type non pris en charge.")
            continue
        try:
            nums = {i: _float_field(f,i,str(i)) for i in (IDX_LIT,IDX_LST,IDX_TARGET,IDX_LIC_1,IDX_LSC_1,IDX_LIA,IDX_LSA)}
            if nums[IDX_LIT] >= nums[IDX_LST]: errors.append(f"{prefix}: LIT >= LST.")
            if nums[IDX_LIC_1] >= nums[IDX_LSC_1]: errors.append(f"{prefix}: LIC >= LSC.")
            if nums[IDX_LIA] >= nums[IDX_LSA]: errors.append(f"{prefix}: LIA >= LSA.")
            if not nums[IDX_LIC_1] <= nums[IDX_TARGET] <= nums[IDX_LSC_1]:
                errors.append(f"{prefix}: cible hors LIC/LSC.")
            if not nums[IDX_LIA] <= nums[IDX_LIC_1] <= nums[IDX_LSC_1] <= nums[IDX_LSA]:
                errors.append(f"{prefix}: limites de contrôle hors limites d'aberration.")
            if not nums[IDX_LIT] <= nums[IDX_TARGET] <= nums[IDX_LST]:
                warnings.append(f"{prefix}: cible hors LIT/LST; vérifier le profil natif.")
            # Known numerical fields, including duplicates; blanks in optional native variants are advisory.
            for i in (IDX_CP_1,IDX_CPK,IDX_CP_2,IDX_LIC_2,IDX_LSC_2,IDX_LIT_2,IDX_LST_2,IDX_I_MAX,IDX_RISQUE_ALPHA,IDX_RISQUE_BETA,IDX_LIMITE_ALPHA,IDX_LIMITE_BETA,IDX_LIC_ELARGIE,IDX_LSC_ELARGIE):
                if f[i].strip(): _float_field(f,i,str(i))
                else: warnings.append(f"{prefix}: champ numérique {i} vide (profil à vérifier).")
            for a,b in ((IDX_LIC_2,IDX_LIC_1),(IDX_LSC_2,IDX_LSC_1),(IDX_LIT_2,IDX_LIT),(IDX_LST_2,IDX_LST)):
                if f[a].strip() and _float_field(f,a,str(a)) != nums[b]:
                    warnings.append(f"{prefix}: champ {a} différent de {b}; variante à vérifier.")
            for i in (IDX_CP_1, IDX_CPK, IDX_CP_2):
                if f[i].strip() and _float_field(f,i,str(i)) <= 0:
                    warnings.append(f"{prefix}: objectif de capacité non positif au champ {i}.")
            for i in (IDX_RISQUE_ALPHA,IDX_RISQUE_BETA):
                if f[i].strip() and not 0 <= _float_field(f,i,str(i)) <= 1:
                    errors.append(f"{prefix}: risque hors [0,1] au champ {i}.")
        except InputError as exc:
            errors.append(f"{prefix}: {exc}")
    profile, pw, pe = verify_profile_document(doc)
    # Structural failures are blocking; unmatched original profile is not proof of corruption.
    report = "Validation CAP (périmètre connu)\n" + "\n".join("ERREUR: "+x for x in errors) + "\n" + "\n".join("AVERTISSEMENT: "+x for x in warnings)
    report += f"\n\n{len(errors)} erreur(s) bloquante(s), {len(warnings)+pw+pe} avertissement(s) / écarts de profil.\n\n" + profile
    return report, len(warnings)+pw+pe, len(errors)


def export_payload(items, pn, original_doc=None):
    # Exact original bytes only when all fields, order, version and PN are unchanged.
    if original_doc and original_doc.original_bytes is not None and original_doc.version == CAP_VERSION:
        if len(items) == len(original_doc.records) and all(isinstance(item,ImportedCharacteristic) and item.fields[IDX_PN] == pn and item.fields[2:] == tuple(rec.fields[2:]) for item,rec in zip(items,original_doc.records)):
            # Text-only edits: keep original index, native fields, header, line endings and encoding.
            if all(item.fields == tuple(rec.fields) for item,rec in zip(items,original_doc.records)):
                report, _, errors = verify_cap_document(original_doc)
                if errors: raise InputError(report)
                return original_doc.original_bytes
            original, enc = decode_cap(original_doc.original_bytes)
            parts = re.split(r"(\r\n|\n|\r)",original)
            for item,rec in zip(items,original_doc.records):
                parts[(rec.source_line-1)*2] = ";".join(item.fields)
            text = "".join(parts)
            report, _, errors = verify_cap_document(parse_cap_text(text,enc))
            if errors: raise InputError(report)
            if enc == "utf-16":
                bom = original_doc.original_bytes[:2]
                return bom + text.encode("utf-16-le" if bom==b"\xff\xfe" else "utf-16-be")
            try: return text.encode(enc)
            except UnicodeEncodeError as exc: raise InputError("Le texte modifié ne peut pas être représenté dans l'encodage du CAP original.") from exc
    return b"\xff\xfe" + build_cap(items,pn).encode("utf-16-le")


def compare_records(generated: List[List[str]], reference: CAPDocument) -> str:
    out: List[str] = [f"Comparaison généré ↔ {reference.path or 'CAP référence'}", ""]
    if len(generated) != len(reference.records):
        out.append(f"⚠ Nombre d'enregistrements : généré {len(generated)}, référence {len(reference.records)}")
        out.append("")

    count = min(len(generated), len(reference.records))
    total_diff = abs(len(generated)-len(reference.records)) * CAP_FIELD_COUNT
    for i in range(count):
        g = generated[i]
        r = reference.records[i].fields
        out.append(f"#{i + 1} {g[IDX_TYPE]} {g[IDX_LABEL]}")
        if len(r) != CAP_FIELD_COUNT:
            out.append(f"  ✗ Référence : {len(r)} champs")
            total_diff += 1
            continue
        diffs = [(idx, g[idx], r[idx]) for idx in range(CAP_FIELD_COUNT) if g[idx] != r[idx]]
        total_diff += len(diffs)
        if not diffs:
            out.append("  ✓ 77/77 champs identiques")
        else:
            out.append(f"  {len(diffs)} champ(s) différent(s):")
            for idx, gv, rv in diffs[:30]:
                out.append(f"    [{idx:02d}] généré={gv!r} | référence={rv!r}")
            if len(diffs) > 30:
                out.append(f"    ... {len(diffs) - 30} différence(s) supplémentaire(s)")
        out.append("")
    out.append(f"Total différences de champs : {total_diff}")
    return "\n".join(out)


def inspect_pasted_rows(raw, existing=()):
    """Return proposed items and physical line ranges, without modifying project."""
    pending, errors = [], []
    labels={(x.label or auto_label(x)).casefold() for x in existing}
    if not raw.strip(): return [], []
    first = next(line for line in raw.splitlines() if line.strip())
    delimiter="\t" if "\t" in first else ";"
    try:
        reader=csv.reader(io.StringIO(raw,newline=""),delimiter=delimiter,strict=True)
        while True:
            first_line = reader.line_num + 1
            try:
                row = next(reader)
            except StopIteration:
                break
            line_no=reader.line_num
            if not row or all(not v.strip() for v in row): continue
            try:
                row=[v.strip() for v in row]
                if row[0].upper()=="A":
                    if not 2<=len(row)<=4 or not row[1]: raise InputError("Attribut : A, label, commentaire, variante optionnelle.")
                    mode=row[3].lower() if len(row)>3 and row[3] else "control"
                    if mode not in {"control","limits"}: raise InputError("Mode attribut inconnu.")
                    item=AttributeCharacteristic(clean_cap_text(row[1]),clean_cap_text(row[2]) if len(row)>2 else "",mode)
                else:
                    if not 3<=len(row)<=6: raise InputError("Dimension : 3 à 6 colonnes.")
                    nominal,tmin,tmax=[parse_number(row[i],name) for i,name in enumerate(("nominal","tol min","tol max"))]
                    comment=clean_cap_text(row[3]) if len(row)>3 else ""
                    label=clean_cap_text(row[4]) if len(row)>4 else ""
                    target=parse_number(row[5],"cible") if len(row)>5 and row[5] else None
                    item=VariableCharacteristic(nominal,tmin,tmax,comment,label,target)
                    calculate(item)
                key=(item.label or auto_label(item)).casefold()
                if key in labels: raise InputError("Label dupliqué.")
                labels.add(key); pending.append(item)
            except InputError as exc: errors.append((first_line, line_no, str(exc)))
    except csv.Error as exc: errors.append((first_line, max(first_line, reader.line_num), f"CSV : {exc}"))
    return pending, errors


def parse_pasted_rows(raw, existing=()):
    pending, errors = inspect_pasted_rows(raw, existing)
    if errors:
        raise InputError("Aucune ligne ajoutée.\n" + "\n".join(
            f"Ligne {start}" + (f"–{end}" if end != start else "") + f": {msg}"
            for start, end, msg in errors[:20]))
    return pending


def characteristic_sort_key(item, mode):
    """Stable sorting; compare full tolerance widths within each measurement unit."""
    imported = isinstance(item, ImportedCharacteristic)
    kind = item.fields[IDX_TYPE] if imported else ("A" if isinstance(item, AttributeCharacteristic) else "V")
    if mode == "type":
        return (kind != "V",)
    if mode == "comment":
        return (kind != "V", item.comment.casefold())
    if mode not in {"tight", "wide"}:
        raise InputError("Mode de tri inconnu.")
    if kind == "A":
        return (1, "", Decimal(0))
    with localcontext() as ctx:
        ctx.prec = 220
        if imported:
            unit = item.fields[IDX_UNIT].strip().casefold()
            width = parse_number(item.fields[IDX_LST], "LST") - parse_number(item.fields[IDX_LIT], "LIT")
        else:
            unit = (getattr(item, "unit", UNIT) or UNIT).casefold()
            width = as_decimal(item.tol_max) - as_decimal(item.tol_min)
        return (0, unit, width if mode == "tight" else -width)


