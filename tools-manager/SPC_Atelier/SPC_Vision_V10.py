import csv
import io
import math
import os
import re
import tempfile
import sys
from decimal import Decimal, InvalidOperation, localcontext
import tkinter as tk
from dataclasses import dataclass, replace as dc_replace
from pathlib import Path
from tkinter import filedialog, messagebox, ttk, simpledialog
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
    f[IDX_UNIT] = UNIT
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
            unit = UNIT.casefold()
            width = as_decimal(item.tol_max) - as_decimal(item.tol_min)
        return (0, unit, width if mode == "tight" else -width)


class PasteDialog(tk.Toplevel):
    def __init__(self, parent, callback, existing=()):
        super().__init__(parent)
        self.existing = tuple(existing)
        self.errors = []
        self.error_lines = set()
        self._validation_job = None
        self._gutter_job = None
        self.title("Coller plusieurs caractéristiques")
        self.geometry("800x450")
        scale = float(self.tk.call("tk", "scaling"))
        self.minsize(max(520, round(520 * scale / 2)), max(300, round(300 * scale / 1.5)))
        self.transient(parent)
        self.grab_set()
        self.callback = callback

        frame = ttk.Frame(self, padding=12)
        frame.pack(fill="both", expand=True)
        frame.columnconfigure(0, weight=1)
        frame.rowconfigure(2, weight=1)
        instructions = ttk.Label(
            frame,
            text="Collez depuis Excel : nominal | tol min | tol max | libellé | label (optionnel) | cible (optionnelle)",
            justify="left", wraplength=480,
        )
        instructions.grid(row=0, column=0, sticky="ew")
        visual_hint = ttk.Label(
            frame,
            text="Visuel : A | label | libellé | control/limits (optionnel)",
            foreground="#555", justify="left", wraplength=480,
        )
        visual_hint.grid(row=1, column=0, sticky="ew", pady=(2, 8))
        def wrap_hints(event):
            width = max(100, event.width - 24)
            instructions.configure(wraplength=width)
            visual_hint.configure(wraplength=width)
            if hasattr(self, "feedback"):
                self.feedback.configure(wraplength=width)
        frame.bind("<Configure>", wrap_hints)

        editor = ttk.Frame(frame)
        editor.grid(row=2, column=0, sticky="nsew")
        editor.rowconfigure(0, weight=1)
        editor.columnconfigure(1, weight=1)
        self.gutter = tk.Canvas(editor, width=48, background="#f0f2f5", highlightthickness=0)
        self.gutter.grid(row=0, column=0, sticky="ns")
        self.text = tk.Text(editor, wrap="none", font=("Consolas", 10), width=1, height=1, undo=True)
        self.text.tag_configure("invalid", background="#ffe2e2", foreground="#a01919")
        self.text.tag_raise("sel")
        sy = ttk.Scrollbar(editor, orient="vertical", command=self.text.yview)
        sx = ttk.Scrollbar(editor, orient="horizontal", command=self.text.xview)
        def on_scroll(first, last):
            sy.set(first, last)
            self.schedule_gutter()
        self.text.configure(yscrollcommand=on_scroll, xscrollcommand=sx.set)
        self.text.grid(row=0, column=1, sticky="nsew")
        sy.grid(row=0, column=2, sticky="ns")
        sx.grid(row=1, column=1, sticky="ew")
        self.text.bind("<Configure>", lambda _e: self.schedule_gutter())
        self.gutter.bind("<Button-1>", self.click_gutter)
        self.text.bind("<<Modified>>", self.on_modified)
        self.text.bind("<ButtonRelease-1>", lambda _e: self.show_current_error(), add="+")
        self.text.bind("<KeyRelease>", lambda _e: self.show_current_error(), add="+")

        btns = ttk.Frame(frame)
        btns.grid(row=3, column=0, sticky="ew", pady=(8, 0))
        ttk.Button(btns, text="Annuler", command=self.destroy).pack(side="right")
        ttk.Button(btns, text="Ajouter", command=self.submit).pack(side="right", padx=(0, 8))
        self.next_btn = ttk.Button(btns, text="Erreur suivante", command=self.next_error, state="disabled")
        self.next_btn.pack(side="left")
        self.feedback = tk.Label(frame, text="Collez les lignes à vérifier.", anchor="w", justify="left", fg="#555555", wraplength=480)
        self.feedback.grid(row=4, column=0, sticky="ew", pady=(4, 0))
        self.bind("<Escape>", lambda _e: self.destroy())
        def submit_shortcut(_event):
            self.submit()
            return "break"
        self.text.bind("<Control-Return>", submit_shortcut)
        self.text.focus_set()
        self.schedule_gutter()

    def destroy(self):
        for name in ("_validation_job", "_gutter_job"):
            job = getattr(self, name, None)
            if job is not None:
                self.after_cancel(job)
                setattr(self, name, None)
        super().destroy()

    def on_modified(self, _event=None):
        if not self.text.edit_modified():
            return
        self.text.edit_modified(False)
        self.schedule_gutter()
        if self._validation_job is not None:
            self.after_cancel(self._validation_job)
        self._validation_job = self.after(180, self.validate_rows)

    def schedule_gutter(self):
        if self._gutter_job is None:
            self._gutter_job = self.after_idle(self.redraw_gutter)

    def redraw_gutter(self):
        self._gutter_job = None
        self.gutter.delete("all")
        # dlineinfo tracks visible text positions including DPI and scrolling.
        index = self.text.index("@0,0 linestart")
        last = int(self.text.index("end-1c").split(".")[0])
        digits = max(3, len(str(last)))
        from tkinter import font as tkfont
        font = tkfont.Font(root=self, font=self.text.cget("font"))
        width = font.measure("9" * digits) + 16
        if int(self.gutter.cget("width")) != width:
            self.gutter.configure(width=width)
        while True:
            info = self.text.dlineinfo(index)
            if info is None:
                break
            line = int(index.split(".")[0])
            _, y, _, height, baseline = info
            if line in self.error_lines:
                self.gutter.create_rectangle(0, y, width, y+height, fill="#f7baba", outline="")
            self.gutter.create_text(width-7, y+baseline, text=str(line), anchor="se", font=self.text.cget("font"), fill="#a01919" if line in self.error_lines else "#526070")
            if line >= last:
                break
            index = f"{line+1}.0"

    def validate_rows(self):
        if self._validation_job is not None:
            self.after_cancel(self._validation_job)
            self._validation_job = None
        raw = self.text.get("1.0", "end-1c")
        pending, self.errors = inspect_pasted_rows(raw, self.existing)
        self.error_lines = {i for start, end, _ in self.errors for i in range(start, end+1)}
        self.text.tag_remove("invalid", "1.0", "end")
        for start, end, _ in self.errors:
            self.text.tag_add("invalid", f"{start}.0", f"{end+1}.0")
        self.next_btn.configure(state="normal" if self.errors else "disabled")
        self.valid_count = len(pending)
        self.show_current_error()
        self.schedule_gutter()
        return not self.errors

    def show_current_error(self):
        if self.errors:
            line = int(self.text.index("insert").split(".")[0])
            start, end, msg = next((e for e in self.errors if e[0] <= line <= e[1]), self.errors[0])
            location = str(start) if start == end else f"{start}–{end}"
            self.feedback.configure(text=f"{len(self.errors)} erreur(s) • Ligne {location} : {msg[:240]}", fg="#a01919")
        elif hasattr(self, "valid_count"):
            self.feedback.configure(text=f"{self.valid_count} ligne(s) valide(s). Aucune ligne ajoutée avant validation.", fg="#176637")

    def click_gutter(self, event):
        line = int(self.text.index(f"@0,{event.y}").split(".")[0])
        self.text.mark_set("insert", f"{line}.0")
        self.text.focus_set()
        self.show_current_error()

    def next_error(self):
        if not self.errors:
            return
        line = int(self.text.index("insert").split(".")[0])
        start = next((e[0] for e in self.errors if e[0] > line), self.errors[0][0])
        self.text.mark_set("insert", f"{start}.0")
        self.text.see("insert")
        self.text.focus_set()
        self.show_current_error()

    def submit(self):
        raw = self.text.get("1.0", "end-1c")
        if not raw.strip():
            return
        if not self.validate_rows():
            self.text.mark_set("insert", f"{self.errors[0][0]}.0")
            self.text.see("insert")
            self.text.focus_set()
            self.show_current_error()
            return
        try:
            self.callback(raw)
        except Exception as exc:
            messagebox.showerror("Coller", str(exc), parent=self)
            return
        self.destroy()


class AdvancedDialog(tk.Toplevel):
    def __init__(self, parent, kind: str, target_value: str, aux_mode: str, callback):
        super().__init__(parent)
        self.title("Options avancées")
        self.geometry("430x210")
        self.resizable(False, False)
        self.transient(parent)
        self.grab_set()
        self.callback = callback
        self.kind = kind

        self.target_var = tk.StringVar(value=target_value)
        self.mode_var = tk.StringVar(value=aux_mode or "control")

        frame = ttk.Frame(self, padding=14)
        frame.pack(fill="both", expand=True)

        if kind == "Dimension":
            ttk.Label(frame, text="Cible SPC personnalisée (optionnel)", font=("Segoe UI", 10, "bold")).pack(anchor="w")
            ttk.Entry(frame, textvariable=self.target_var, width=24).pack(anchor="w", pady=(5, 8))
            ttk.Label(frame, text="Laissez vide pour utiliser automatiquement le milieu LIT/LST.", foreground="#555", wraplength=380).pack(anchor="w")
        else:
            ttk.Label(frame, text="Variante du contrôle visuel", font=("Segoe UI", 10, "bold")).pack(anchor="w")
            ttk.Combobox(frame, textvariable=self.mode_var, values=("control", "limits"), state="readonly", width=18).pack(anchor="w", pady=(5, 8))
            ttk.Label(
                frame,
                text="control = variante validée par votre aller-retour SPC. limits = autre variante authentique observée.",
                foreground="#555",
                wraplength=380,
            ).pack(anchor="w")

        buttons = ttk.Frame(frame)
        buttons.pack(fill="x", side="bottom")
        ttk.Button(buttons, text="Annuler", command=self.destroy).pack(side="right")
        ttk.Button(buttons, text="OK", command=self.submit).pack(side="right", padx=(0, 8))

    def submit(self):
        target: Optional[float] = None
        if self.kind == "Dimension" and self.target_var.get().strip():
            try:
                target = parse_number(self.target_var.get(), "Cible")
            except InputError as exc:
                messagebox.showerror("Options avancées", str(exc), parent=self)
                return
        mode = self.mode_var.get() if self.kind == "Visuel" else "control"
        self.callback(target, mode)
        self.destroy()


class App:
    def __init__(self, root: tk.Tk):
        self.root = root
        self.root.title(APP_TITLE)
        self.root.geometry("1420x790")
        self.root.minsize(1100, 640)

        self.items: List[Characteristic] = []
        self.original_doc = None
        self.edit_index: Optional[int] = None
        self.draft_target_override: Optional[float] = None
        self.draft_aux_mode = "control"

        self.pn_var = tk.StringVar(value="")
        self.type_var = tk.StringVar(value="Dimension")
        self.nominal_var = tk.StringVar()
        self.tolerance_var = tk.StringVar(value="±0,10")
        self.comment_var = tk.StringVar(value="Contrôle diamètre")
        self.label_var = tk.StringVar()
        self.advanced_state_var = tk.StringVar(value="Auto")
        self.status_var = tk.StringVar(value="Prêt.")

        self._build_menu()
        self._build_ui()
        self._bind_shortcuts()
        self.root.protocol("WM_DELETE_WINDOW", self.close_project)
        self.refresh_all()

    def _build_menu(self):
        menu = tk.Menu(self.root)
        file_menu = tk.Menu(menu, tearoff=False)
        file_menu.add_command(label="Importer CAP…", command=self.import_cap)
        file_menu.add_command(label="Nouveau", command=self.new_project)
        file_menu.add_command(label="Charger un exemple fictif", command=self.load_example)
        menu.add_cascade(label="Fichier", menu=file_menu)
        tools_menu = tk.Menu(menu, tearoff=False)
        tools_menu.add_command(label="Vérifier un CAP…", command=self.verify_cap_file)
        tools_menu.add_command(label="Comparer avec un CAP SPC…", command=self.compare_to_cap)
        tools_menu.add_separator()
        tools_menu.add_command(label="Afficher le CAP généré", command=self.show_generated_cap)
        tools_menu.add_command(label="Inspecter les 77 champs sélectionnés", command=self.show_record_fields)
        menu.add_cascade(label="Outils", menu=tools_menu)
        self.root.config(menu=menu)

    def _build_ui(self):
        outer = ttk.Frame(self.root, padding=12)
        outer.pack(fill="both", expand=True)

        top = ttk.Frame(outer)
        top.pack(fill="x", pady=(0, 10))
        ttk.Label(top, text="Produit / PN", font=("Segoe UI", 10, "bold")).pack(side="left")
        ttk.Entry(top, textvariable=self.pn_var, width=24, font=("Segoe UI", 11)).pack(side="left", padx=(8, 14))
        ttk.Label(top, text="Caractéristiques SPC", font=("Segoe UI", 16, "bold")).pack(side="left")
        self.export_btn = ttk.Button(top, text="Exporter CAP", command=self.export_cap)
        self.export_btn.pack(side="right")

        entry = ttk.LabelFrame(outer, text="Ajouter / modifier", padding=10)
        entry.pack(fill="x", pady=(0, 10))

        for col, title in enumerate(("Type", "Nominal", "Tolérance", "Libellé / contrôle", "Label SPC (optionnel)")):
            ttk.Label(entry, text=title).grid(row=0, column=col, sticky="w")

        self.type_combo = ttk.Combobox(entry, textvariable=self.type_var, values=("Dimension", "Visuel"), state="readonly", width=12)
        self.type_combo.grid(row=1, column=0, sticky="ew", padx=(0, 8))
        self.nominal_entry = ttk.Entry(entry, textvariable=self.nominal_var, width=14)
        self.nominal_entry.grid(row=1, column=1, sticky="ew", padx=(0, 8))
        self.tol_entry = ttk.Entry(entry, textvariable=self.tolerance_var, width=16)
        self.tol_entry.grid(row=1, column=2, sticky="ew", padx=(0, 8))
        self.comment_combo = ttk.Combobox(entry, textvariable=self.comment_var, values=COMMON_COMMENTS, width=28)
        self.comment_combo.grid(row=1, column=3, sticky="ew", padx=(0, 8))
        self.label_entry = ttk.Entry(entry, textvariable=self.label_var, width=28)
        self.label_entry.grid(row=1, column=4, sticky="ew", padx=(0, 8))

        button_box = ttk.Frame(entry)
        button_box.grid(row=1, column=5, sticky="ew")
        self.save_row_btn = ttk.Button(button_box, text="Ajouter", command=self.add_or_update)
        self.save_row_btn.pack(side="left", fill="x", expand=True)
        ttk.Button(button_box, text="Avancé…", command=self.open_advanced_dialog).pack(side="left", padx=(6, 0))

        self.hint_label = ttk.Label(entry, text="Tolérance : ±0,10   •   -0,10/0   •   0/+0,05", foreground="#555")
        self.hint_label.grid(row=2, column=1, columnspan=3, sticky="w", pady=(6, 0))
        ttk.Label(entry, textvariable=self.advanced_state_var, foreground="#555").grid(row=2, column=4, sticky="w", pady=(6, 0))
        ttk.Button(entry, text="Effacer", command=self.clear_form).grid(row=2, column=5, sticky="e", pady=(6, 0))

        entry.columnconfigure(3, weight=1)
        entry.columnconfigure(4, weight=1)
        self.type_combo.bind("<<ComboboxSelected>>", self.change_type)
        for widget in (self.nominal_entry, self.tol_entry, self.comment_combo, self.label_entry):
            widget.bind("<Return>", lambda _e: self.add_or_update())
        self.comment_combo.bind("<KeyRelease>", self._autocomplete_comments)

        pane = ttk.Panedwindow(outer, orient=tk.HORIZONTAL)
        pane.pack(fill="both", expand=True)

        left = ttk.LabelFrame(pane, text="Caractéristiques", padding=6)
        right = ttk.LabelFrame(pane, text="Aperçu SPC", padding=6)
        pane.add(left, weight=3)
        pane.add(right, weight=2)

        sort_bar = ttk.Frame(left)
        sort_bar.pack(fill="x", pady=(0, 5))
        self.sort_options = {
            "Type : dimensions / visuels": "type",
            "Tolérance : serrée → large": "tight",
            "Tolérance : large → serrée": "wide",
            "Type puis libellé de contrôle": "comment",
        }
        self.sort_var = tk.StringVar(value="Tolérance : serrée → large")
        ttk.Label(sort_bar, text="Organiser :").pack(side="left")
        ttk.Combobox(sort_bar, textvariable=self.sort_var, values=list(self.sort_options), state="readonly", width=30).pack(side="left", padx=6)
        ttk.Button(sort_bar, text="Trier", command=self.sort_characteristics).pack(side="left")
        grid_frame = ttk.Frame(left)
        grid_frame.pack(fill="both", expand=True)
        cols = ("idx", "type", "label", "comment", "nominal", "tol", "target")
        self.grid = ttk.Treeview(grid_frame, columns=cols, show="headings", selectmode="extended")
        headings = {
            "idx": "#", "type": "Type", "label": "Label", "comment": "Libellé",
            "nominal": "Nominal", "tol": "Tolérance", "target": "Cible",
        }
        widths = {"idx": 38, "type": 72, "label": 210, "comment": 230, "nominal": 90, "tol": 110, "target": 100}
        for c in cols:
            self.grid.heading(c, text=headings[c])
            self.grid.column(c, width=widths[c], minwidth=35, anchor="w" if c in ("label", "comment") else "center")
        sy = ttk.Scrollbar(grid_frame, orient="vertical", command=self.grid.yview)
        self.grid.configure(yscrollcommand=sy.set)
        self.grid.grid(row=0, column=0, sticky="nsew")
        sy.grid(row=0, column=1, sticky="ns")
        grid_frame.rowconfigure(0, weight=1)
        grid_frame.columnconfigure(0, weight=1)
        self.grid.bind("<Double-1>", lambda _e: self.edit_selected())
        self.grid.bind("<<TreeviewSelect>>", lambda _e: self.update_preview())

        row_buttons = ttk.Frame(left)
        row_buttons.pack(fill="x", pady=(7, 0))
        ttk.Button(row_buttons, text="Modifier", command=self.edit_selected).pack(side="left")
        ttk.Button(row_buttons, text="Dupliquer", command=self.duplicate_selected).pack(side="left", padx=(6, 0))
        ttk.Button(row_buttons, text="Supprimer", command=self.delete_selected).pack(side="left", padx=(6, 0))
        ttk.Button(row_buttons, text="↑", width=3, command=lambda: self.move_selected(-1)).pack(side="left", padx=(12, 0))
        ttk.Button(row_buttons, text="↓", width=3, command=lambda: self.move_selected(1)).pack(side="left", padx=(4, 0))
        ttk.Button(row_buttons, text="Coller plusieurs…", command=self.open_paste_dialog).pack(side="right")

        preview_frame = ttk.Frame(right)
        preview_frame.pack(fill="both", expand=True)
        self.preview = ttk.Treeview(preview_frame, columns=("field", "value"), show="headings")
        self.preview.heading("field", text="Valeur")
        self.preview.heading("value", text="Résultat")
        self.preview.column("field", width=165, anchor="w")
        self.preview.column("value", width=165, anchor="e")
        self.preview.pack(fill="both", expand=True)

        footer = ttk.Frame(outer)
        footer.pack(fill="x", pady=(8, 0))
        ttk.Label(footer, textvariable=self.status_var).pack(side="left")
        ttk.Label(footer, text="Ctrl/Shift = sélection multiple • Ctrl+A = tout • Suppr = supprimer", foreground="#666").pack(side="right")

        self._sync_form_type()

    def _bind_shortcuts(self):
        self.grid.bind("<Delete>", lambda _e: self.delete_selected())
        self.grid.bind("<Control-a>", self.select_all_rows)
        self.grid.bind("<Control-A>", self.select_all_rows)
        self.grid.bind("<Control-d>", lambda _e: self.duplicate_selected())
        self.grid.bind("<Control-D>", lambda _e: self.duplicate_selected())
        self.pn_var.trace_add("write", lambda *_: self.refresh_status())

    def change_type(self, _event=None):
        self.label_var.set("")
        self.comment_var.set("Contrôle visuel" if self.type_var.get()=="Visuel" else "Contrôle diamètre")
        self.draft_target_override = None
        self.draft_aux_mode = "control"
        self._sync_form_type()

    def _sync_form_type(self):
        is_visual = self.type_var.get() == "Visuel"
        state = "disabled" if is_visual else "normal"
        self.nominal_entry.configure(state=state)
        self.tol_entry.configure(state=state)
        if is_visual:
            self.hint_label.configure(text="Visuel : label + libellé. Aucun calcul dimensionnel.")
        else:
            self.hint_label.configure(text="Tolérance : ±0,10   •   -0,10/0   •   0/+0,05")
        self._refresh_advanced_state()

    def _autocomplete_comments(self, _event=None):
        typed = self.comment_var.get().strip().lower()
        dynamic = list(COMMON_COMMENTS)
        for item in self.items:
            c = item.comment.strip()
            if c and c not in dynamic:
                dynamic.append(c)
        if typed:
            matches = [x for x in dynamic if typed in x.lower()]
            self.comment_combo.configure(values=matches or dynamic)
        else:
            self.comment_combo.configure(values=dynamic)

    def _refresh_advanced_state(self):
        if self.type_var.get() == "Visuel":
            self.advanced_state_var.set(f"Avancé : {self.draft_aux_mode}")
        elif self.draft_target_override is None:
            self.advanced_state_var.set("Cible : auto")
        else:
            self.advanced_state_var.set(f"Cible : {compact(self.draft_target_override)}")

    def open_advanced_dialog(self):
        target_text = "" if self.draft_target_override is None else compact(self.draft_target_override)
        AdvancedDialog(
            self.root,
            self.type_var.get(),
            target_text,
            self.draft_aux_mode,
            self._apply_advanced,
        )

    def _apply_advanced(self, target: Optional[float], mode: str):
        self.draft_target_override = target
        self.draft_aux_mode = mode
        self._refresh_advanced_state()

    def clear_form(self):
        self.edit_index = None
        self.draft_target_override = None
        self.draft_aux_mode = "control"
        self.type_var.set("Dimension")
        self.nominal_var.set("")
        self.tolerance_var.set("±0,10")
        self.comment_var.set("Contrôle diamètre")
        self.label_var.set("")
        self.save_row_btn.configure(text="Ajouter")
        self._sync_form_type()
        self.nominal_entry.focus_set()

    def add_or_update(self):
        try:
            if self.type_var.get() == "Visuel":
                label = clean_cap_text(self.label_var.get()) or "Contrôle visuel"
                item: Characteristic = AttributeCharacteristic(
                    label=label,
                    comment=clean_cap_text(self.comment_var.get()),
                    aux_mode=self.draft_aux_mode,
                )
            else:
                nominal = parse_number(self.nominal_var.get(), "Nominal")
                tmin, tmax = parse_tolerance(self.tolerance_var.get())
                item = VariableCharacteristic(
                    nominal=nominal,
                    tol_min=tmin,
                    tol_max=tmax,
                    comment=clean_cap_text(self.comment_var.get()),
                    label=clean_cap_text(self.label_var.get()),
                    target_override=self.draft_target_override,
                )
                calculate(item)
        except Exception as exc:
            messagebox.showerror("Saisie", str(exc), parent=self.root)
            return

        try:
            label = item.label or auto_label(item)
            if any((x.label or auto_label(x)).casefold() == label.casefold() for i,x in enumerate(self.items) if i != self.edit_index):
                raise InputError("Une autre caractéristique possède déjà ce label.")
        except InputError as exc:
            messagebox.showerror("Saisie",str(exc),parent=self.root)
            return
        if self.edit_index is None:
            self.items.append(item)
            select_index = len(self.items) - 1
        else:
            select_index = self.edit_index
            self.items[self.edit_index] = item
        self.clear_form()
        self.refresh_all(select_index=select_index)

    def select_all_rows(self, _event=None):
        self.grid.selection_set(*self.grid.get_children())
        return "break"

    def selected_indices(self) -> List[int]:
        indices = []
        for iid in self.grid.selection():
            try:
                idx = int(iid)
            except ValueError:
                continue
            if 0 <= idx < len(self.items):
                indices.append(idx)
        return sorted(set(indices))

    def selected_index(self) -> Optional[int]:
        indices = self.selected_indices()
        return indices[0] if len(indices) == 1 else None

    def single_selection_required(self) -> bool:
        if len(self.selected_indices()) > 1:
            messagebox.showinfo("Sélection", "Sélectionnez une seule caractéristique pour cette action.", parent=self.root)
            return False
        return True

    def edit_selected(self):
        if not self.single_selection_required():
            return
        if self.edit_index is not None:
            messagebox.showinfo("Modification", "Enregistrez ou effacez la saisie en cours.",parent=self.root)
            return
        idx = self.selected_index()
        if idx is None or idx < 0 or idx >= len(self.items):
            return
        item = self.items[idx]
        if isinstance(item, ImportedCharacteristic):
            # Preserve every unknown/native field; do not reconstruct dimensions from label text.
            if self.edit_index is not None:
                messagebox.showinfo("Modification", "Enregistrez ou effacez la saisie en cours.",parent=self.root)
                return
            label = simpledialog.askstring("CAP importé", "Label (limites natives conservées)", initialvalue=item.label,parent=self.root)
            if label is None: return
            comment = simpledialog.askstring("CAP importé", "Libellé / commentaire", initialvalue=item.comment,parent=self.root)
            if comment is None: return
            try:
                fields=list(item.fields)
                fields[IDX_LABEL]=clean_cap_text(label)
                fields[IDX_COMMENT]=clean_cap_text(comment)
                if not fields[IDX_LABEL] or any((x.label or auto_label(x)).casefold()==fields[IDX_LABEL].casefold() for i,x in enumerate(self.items) if i!=idx):
                    raise InputError("Label vide ou dupliqué.")
                self.items[idx]=ImportedCharacteristic(tuple(fields))
                self.refresh_all(idx)
            except InputError as exc: messagebox.showerror("Modification",str(exc),parent=self.root)
            return
        self.edit_index = idx
        if isinstance(item, AttributeCharacteristic):
            self.type_var.set("Visuel")
            self.nominal_var.set("")
            self.tolerance_var.set("")
            self.label_var.set(item.label)
            self.comment_var.set(item.comment)
            self.draft_target_override = None
            self.draft_aux_mode = item.aux_mode
        else:
            self.type_var.set("Dimension")
            self.nominal_var.set(compact(item.nominal))
            self.tolerance_var.set(tolerance_text(item))
            self.label_var.set(item.label)
            self.comment_var.set(item.comment)
            self.draft_target_override = item.target_override
            self.draft_aux_mode = "control"
        self.save_row_btn.configure(text="Enregistrer")
        self._sync_form_type()

    def duplicate_selected(self):
        if not self.single_selection_required():
            return
        idx = self.selected_index()
        if idx is None: return
        if self.edit_index is not None:
            messagebox.showinfo("Modification", "Enregistrez ou effacez la saisie en cours.",parent=self.root)
            return
        item = self.items[idx]
        base = item.label or auto_label(item)
        existing = {(x.label or auto_label(x)).casefold() for x in self.items}
        n=2
        while f"{base} ({n})".casefold() in existing: n+=1
        label=f"{base} ({n})"
        if isinstance(item,ImportedCharacteristic):
            fields=list(item.fields); fields[IDX_LABEL]=label
            clone=ImportedCharacteristic(tuple(fields))
        else:
            clone=dc_replace(item,label=label)
        self.items.insert(idx+1,clone)
        self.refresh_all(idx+1)


    def delete_selected(self):
        indices = self.selected_indices()
        if not indices:
            return
        if self.edit_index is not None:
            messagebox.showinfo("Modification", "Enregistrez ou effacez la saisie en cours.", parent=self.root)
            return
        if len(indices) > 1 and not messagebox.askyesno(
            "Supprimer les caractéristiques",
            f"Supprimer les {len(indices)} caractéristiques sélectionnées ?",
            parent=self.root,
        ):
            return
        for idx in reversed(indices):
            del self.items[idx]
        self.clear_form()
        self.refresh_all(select_index=min(indices[0], len(self.items) - 1) if self.items else None)

    def move_selected(self, delta: int):
        if not self.single_selection_required():
            return
        idx = self.selected_index()
        if idx is None:
            return
        if self.edit_index is not None:
            messagebox.showinfo("Modification", "Enregistrez ou effacez la saisie en cours.",parent=self.root)
            return
        new = idx + delta
        if new < 0 or new >= len(self.items):
            return
        self.items[idx], self.items[new] = self.items[new], self.items[idx]
        self.refresh_all(select_index=new)

    def sort_characteristics(self):
        if self.edit_index is not None:
            messagebox.showinfo("Modification", "Enregistrez ou effacez la saisie en cours.", parent=self.root)
            return
        if len(self.items) < 2:
            return
        mode = self.sort_options[self.sort_var.get()]
        try:
            ordered = sorted(self.items, key=lambda item: characteristic_sort_key(item, mode))
        except InputError as exc:
            messagebox.showerror("Tri", str(exc), parent=self.root)
            return
        if all(a is b for a,b in zip(ordered, self.items)):
            return
        if self.original_doc is not None and not messagebox.askyesno("Tri CAP importé", "Modifier l'ordre des caractéristiques et leur numérotation au prochain export ? Les autres champs sont conservés.", parent=self.root):
            return
        selected = {id(self.items[i]) for i in self.selected_indices()}
        self.items[:] = ordered
        self.refresh_all()
        indices = [str(i) for i,x in enumerate(self.items) if id(x) in selected]
        if indices:
            self.grid.selection_set(*indices)
            self.grid.focus(indices[0])
            self.grid.see(indices[0])
            self.update_preview()
        self.status_var.set("Ordre des caractéristiques mis à jour pour le prochain export.")

    def open_paste_dialog(self):
        PasteDialog(self.root, self.add_pasted_rows, self.items)

    def add_pasted_rows(self, raw: str):
        if self.edit_index is not None:
            raise InputError("Enregistrez ou effacez la saisie en cours.")
        pending = parse_pasted_rows(raw, self.items)
        self.items.extend(pending)
        self.refresh_all(select_index=len(self.items)-1 if pending else None)


    def refresh_grid(self, select_index: Optional[int] = None):
        for iid in self.grid.get_children():
            self.grid.delete(iid)
        for idx, item in enumerate(self.items):
            if isinstance(item, ImportedCharacteristic):
                f=item.fields
                values=(idx+1,f[IDX_TYPE],item.label,item.comment,"—",f"{f[IDX_LIT]} / {f[IDX_LST]}",f[IDX_TARGET])
            elif isinstance(item, AttributeCharacteristic):
                target = item.aux_mode if item.aux_mode != "control" else "—"
                values = (idx + 1, "A", item.label, item.comment, "—", "0 / 1", target)
            else:
                target = compact(item.target_override) if item.target_override is not None else "auto"
                values = (
                    idx + 1, "V", item.label or auto_label(item), item.comment,
                    compact(item.nominal), tolerance_text(item), target,
                )
            self.grid.insert("", "end", iid=str(idx), values=values)
        if select_index is not None and 0 <= select_index < len(self.items):
            iid = str(select_index)
            self.grid.selection_set(iid)
            self.grid.focus(iid)
            self.grid.see(iid)

    def update_preview(self):
        for iid in self.preview.get_children():
            self.preview.delete(iid)
        indices = self.selected_indices()
        if len(indices) > 1:
            self.preview.insert("", "end", values=("Sélection multiple", f"{len(indices)} caractéristiques"))
            return
        idx = self.selected_index()
        if idx is None and self.items:
            idx = 0
        if idx is None or not self.items:
            return
        item = self.items[idx]
        if isinstance(item, ImportedCharacteristic):
            f=item.fields
            rows=[("Type",f[IDX_TYPE]+" (CAP importé)"),("Label",item.label),("Libellé",item.comment)]+[(name,f[i]) for i,name in ((IDX_LIT,"LIT"),(IDX_LST,"LST"),(IDX_TARGET,"Cible"),(IDX_LIC_1,"LIC"),(IDX_LSC_1,"LSC"),(IDX_LIA,"LIA"),(IDX_LSA,"LSA"),(IDX_I_MAX,"I Max"),(IDX_LIMITE_ALPHA,"Limite Alpha"),(IDX_LIMITE_BETA,"Limite Béta"))]
        elif isinstance(item, AttributeCharacteristic):
            fields = build_attribute_record(item, "PTEST_PREVIEW", idx + 1)
            rows = [
                ("Type", "Attribut"),
                ("Label", item.label),
                ("Libellé", item.comment or "—"),
                ("LIT / LST", "0 / 1"),
                ("Cible", "0"),
                ("LIC / LSC", "0 / 1"),
                ("I Max", fields[IDX_I_MAX]),
                ("Limite Alpha", fields[IDX_LIMITE_ALPHA]),
                ("Limite Béta", fields[IDX_LIMITE_BETA]),
                ("LIC élargie", fields[IDX_LIC_ELARGIE]),
                ("LSC élargie", fields[IDX_LSC_ELARGIE]),
            ]
        else:
            c = calculate(item)
            rows = [
                ("Type", "Valeur / Normale"),
                ("LIT", decimal_text(c.lit, 4)),
                ("LST", decimal_text(c.lst, 4)),
                ("Cible", decimal_text(c.target, 4) + ("  (forcée)" if item.target_override is not None else "")),
                ("LIC", decimal_text(c.lic, 4)),
                ("LSC", decimal_text(c.lsc, 4)),
                ("LIA", decimal_text(c.lia, 4)),
                ("LSA", decimal_text(c.lsa, 4)),
                ("I Max", decimal_text(c.i_max, 6)),
                ("Limite Alpha", decimal_text(c.limite_alpha_beta, 4)),
                ("Limite Béta", decimal_text(c.limite_alpha_beta, 4)),
                ("LIC élargie", decimal_text(c.lic, 4)),
                ("LSC élargie", decimal_text(c.lsc, 4)),
            ]
        for field, value in rows:
            self.preview.insert("", "end", values=(field, value))

    def refresh_status(self):
        try: pn = clean_cap_text(self.pn_var.get())
        except InputError as exc:
            self.status_var.set(str(exc)); self.export_btn.configure(state="disabled"); return
        if not pn:
            self.status_var.set("Saisissez le PN / Produit.")
            self.export_btn.configure(state="disabled")
        elif not self.items:
            self.status_var.set("Ajoutez au moins une caractéristique.")
            self.export_btn.configure(state="disabled")
        else:
            nv = sum(isinstance(x, VariableCharacteristic) or (isinstance(x,ImportedCharacteristic) and x.fields[IDX_TYPE]=="V") for x in self.items)
            na = len(self.items) - nv
            self.status_var.set(f"{len(self.items)} caractéristique(s) — {nv} dimensionnelle(s), {na} visuelle(s).")
            self.export_btn.configure(state="normal")

    def refresh_all(self, select_index: Optional[int] = None):
        self.refresh_grid(select_index)
        self.update_preview()
        self.refresh_status()

    def close_project(self):
        if not (self.items or self.nominal_var.get().strip() or self.label_var.get().strip()) or messagebox.askyesno("Quitter", "Fermer le projet ? Vérifiez que le CAP a été exporté.",parent=self.root):
            self.root.destroy()

    def new_project(self):
        if (self.items or self.edit_index is not None or self.nominal_var.get().strip() or self.label_var.get().strip()) and not messagebox.askyesno("Nouveau", "Remplacer le projet actuel ?",parent=self.root): return
        self.items=[]; self.original_doc=None; self.pn_var.set(""); self.clear_form(); self.refresh_all()

    def load_example(self):
        if (self.items or self.edit_index is not None or self.nominal_var.get().strip() or self.label_var.get().strip()) and not messagebox.askyesno("Exemple", "Remplacer le projet actuel ?",parent=self.root): return
        self.original_doc=None; self.pn_var.set("PTEST_FICTIF"); self.clear_form(); self.add_example_data()

    def import_cap(self, path=None):
        path=path or filedialog.askopenfilename(title="Importer CAP",filetypes=[("CAP / TXT","*.cap *.txt"),("Tous les fichiers","*.*")])
        if not path: return
        try:
            doc=parse_cap_file(path)
            report,warnings,errors=verify_cap_document(doc)
            self._show_report("Validation import CAP",report)
            if errors: raise InputError("Import bloqué : voir le rapport de validation.")
            pns={r.fields[IDX_PN] for r in doc.records}
            if len(pns)!=1: raise InputError("CAP multi-PN : vérification possible, édition mono-PN uniquement.")
            if not messagebox.askyesno("Importer CAP", "Remplacer le projet courant ? Les 77 champs seront conservés. Les limites importées ne seront pas recalculées.",parent=self.root): return
            self.items=[ImportedCharacteristic(tuple(r.fields)) for r in doc.records]
            self.original_doc=doc; self.pn_var.set(next(iter(pns))); self.clear_form(); self.refresh_all(0)
        except (OSError,InputError) as exc: messagebox.showerror("Importer CAP",str(exc),parent=self.root)

    def add_example_data(self):
        self.items = [
            VariableCharacteristic(29.5, -0.10, 0.0, "Contrôle diamètre", "Ø29.5"),
            VariableCharacteristic(32.3, 0.0, 0.05, "Contrôle diamètre", "Ø32.3"),
            VariableCharacteristic(26.0, -0.10, 0.10, "", "26 +- 0.10"),
            AttributeCharacteristic("Contrôle visuel", "Trace / Rayure / défaut", "control"),
        ]
        self.refresh_all(select_index=0)

    def _show_report(self, title: str, text: str):
        win = tk.Toplevel(self.root)
        win.title(title)
        win.geometry("1000x660")
        frame = ttk.Frame(win, padding=8)
        frame.pack(fill="both", expand=True)
        txt = tk.Text(frame, wrap="none", font=("Consolas", 10))
        sy = ttk.Scrollbar(frame, orient="vertical", command=txt.yview)
        sx = ttk.Scrollbar(frame, orient="horizontal", command=txt.xview)
        txt.configure(yscrollcommand=sy.set, xscrollcommand=sx.set)
        txt.grid(row=0, column=0, sticky="nsew")
        sy.grid(row=0, column=1, sticky="ns")
        sx.grid(row=1, column=0, sticky="ew")
        frame.rowconfigure(0, weight=1)
        frame.columnconfigure(0, weight=1)
        txt.insert("1.0", text)
        txt.configure(state="disabled")

    def verify_cap_file(self):
        path = filedialog.askopenfilename(
            title="Vérifier un CAP SPC Vision",
            filetypes=[("CAP / TXT", "*.cap *.txt"), ("Tous les fichiers", "*.*")],
        )
        if not path:
            return
        try:
            doc = parse_cap_file(path)
            report, warnings, errors = verify_cap_document(doc)
        except (OSError, InputError) as exc:
            messagebox.showerror("Vérifier CAP", str(exc), parent=self.root)
            return
        self._show_report("Vérification CAP", report)
        self.status_var.set(f"CAP vérifié : {warnings} avertissement(s), {errors} erreur(s).")

    def compare_to_cap(self):
        pn = self.pn_var.get().strip()
        if not pn or not self.items:
            messagebox.showinfo("Comparer CAP", "Ajoutez des caractéristiques et renseignez le PN d'abord.", parent=self.root)
            return
        path = filedialog.askopenfilename(
            title="Choisir le CAP SPC Vision de référence",
            filetypes=[("CAP / TXT", "*.cap *.txt"), ("Tous les fichiers", "*.*")],
        )
        if not path:
            return
        try:
            doc = parse_cap_file(path)
            report = compare_records([r.fields for r in parse_cap_text(decode_cap(export_payload(self.items,pn,self.original_doc))[0]).records], doc)
        except (OSError, InputError) as exc:
            messagebox.showerror("Comparer CAP", str(exc), parent=self.root)
            return
        self._show_report("Comparaison CAP", report)
        self.status_var.set(f"Comparaison terminée : {os.path.basename(path)}")

    def show_record_fields(self):
        if not self.single_selection_required():
            return
        idx=self.selected_index()
        if idx is None: return
        item=self.items[idx]
        try:
            if isinstance(item,ImportedCharacteristic): fields=item.fields
            elif isinstance(item,VariableCharacteristic): fields=build_variable_record(item,self.pn_var.get(),idx+1)
            else: fields=build_attribute_record(item,self.pn_var.get(),idx+1)
            names={value:name[4:] for name,value in globals().items() if name.startswith("IDX_")}
            self._show_report("77 champs CAP — lecture seule", "\n".join(f"{i:02d} | {names.get(i,'NON DOCUMENTÉ'):20s} | {v!r}" for i,v in enumerate(fields)))
        except InputError as exc: messagebox.showerror("Champs CAP",str(exc),parent=self.root)

    def show_generated_cap(self):
        pn = self.pn_var.get().strip()
        if not pn or not self.items:
            messagebox.showinfo("CAP généré", "Ajoutez des caractéristiques et renseignez le PN d'abord.", parent=self.root)
            return
        try:
            cap = decode_cap(export_payload(self.items,pn,self.original_doc))[0]
        except Exception as exc:
            messagebox.showerror("CAP généré", str(exc), parent=self.root)
            return
        self._show_report("CAP généré — lecture seule", cap)

    def export_cap(self):
        pn = self.pn_var.get().strip()
        if not pn:
            messagebox.showerror("SPC Vision", "Saisissez le PN / Produit.")
            return
        if not self.items:
            messagebox.showerror("SPC Vision", "Ajoutez au moins une caractéristique.")
            return
        try:
            if self.edit_index is not None or self.nominal_var.get().strip() or self.label_var.get().strip():
                raise InputError("Enregistrez ou effacez la saisie en cours.")
            payload = export_payload(self.items, pn, self.original_doc)
            text,enc=decode_cap(payload)
            report,warnings,errors=verify_cap_document(parse_cap_text(text,enc))
            if errors: raise InputError(report)
            if self.original_doc and payload != self.original_doc.original_bytes:
                if not messagebox.askyesno("CAP modifié", "Les champs natifs sont conservés. Une modification de structure/PN peut réécrire les PN et ordres; les références internes inconnues ne sont pas interprétées. Continuer ?",parent=self.root): return
            if warnings:
                self._show_report("Avertissements avant export",report)
                if not messagebox.askyesno("Validation",f"{warnings} avertissement(s) / écarts de profil. Continuer ?",parent=self.root): return
        except Exception as exc:
            messagebox.showerror("SPC Vision", str(exc))
            return
        path = filedialog.asksaveasfilename(
            title="Exporter SPC Vision CAP",
            defaultextension=".cap",
            initialfile=re.sub(r'[<>:"/\\|?*]',"_",pn)+"_Import.cap",
            filetypes=[("SPC Vision CAP", "*.cap"), ("Tous les fichiers", "*.*")],
        )
        if not path:
            return
        try:
            atomic_write(path,payload)
        except OSError as exc:
            messagebox.showerror("Export CAP",str(exc),parent=self.root)
            return
        self.status_var.set(f"CAP exporté : {Path(path).name}")
        messagebox.showinfo("SPC Vision", f"CAP créé avec succès.\n\n{path}")


def regression_tests():
    # Les valeurs validées par round-trip SPC ne doivent pas changer.
    item = VariableCharacteristic(3.0, -0.125, 0.125)
    f = build_variable_record(item, "P031323", 1)
    assert len(f) == 77
    expected = {
        20: "2.8750", 21: "3.1250", 22: "3.0000", 23: "2.9247", 24: "3.0753",
        25: "2.5000", 26: "3.5000", 27: "2.9247", 28: "3.0753", 29: "2.8750", 30: "3.1250",
        60: "0.041667", 65: "0.0758", 66: "0.0758", 67: "2.9247", 68: "3.0753", 71: "1",
    }
    for idx, value in expected.items():
        assert f[idx] == value, (idx, f[idx], value)

    forced = VariableCharacteristic(197.5, 0.0, 0.03, target_override=197.51)
    ff = build_variable_record(forced, "PTEST", 1)
    assert ff[IDX_TARGET] == "197.5100"

    assert parse_tolerance("±0,10") == (Decimal("-0.1"), Decimal("0.1"))
    assert parse_tolerance("-0,10/0") == (Decimal("-0.1"), Decimal("0"))
    assert parse_tolerance("0/+0,05") == (Decimal("0"), Decimal("0.05"))

    a = build_attribute_record(AttributeCharacteristic("Contrôle visuel", aux_mode="control"), "P031323", 2)
    assert len(a) == 77 and a[IDX_TYPE] == "A" and a[IDX_ATTR_CODE] == "-1" and a[IDX_UNIT] == ""
    assert a[IDX_LIC_ELARGIE] == "0.1988" and a[IDX_LSC_ELARGIE] == "0.8012"
    a2 = build_attribute_record(AttributeCharacteristic("Contrôle visuel", aux_mode="limits"), "P031323", 2)
    assert a2[IDX_LIC_ELARGIE] == "0.0000" and a2[IDX_LSC_ELARGIE] == "1.0000"

    # Test du lecteur/verificateur sur un CAP généré.
    text = build_cap([item, AttributeCharacteristic("Contrôle visuel")], "PTEST")
    doc = parse_cap_text(text, "utf-16", "mémoire")
    assert len(doc.records) == 2
    report, warnings, errors = verify_cap_document(doc)
    assert errors == 0, report


if __name__ == "__main__":
    regression_tests()
    if "--self-test" in sys.argv:
        print("Tests de régression : OK")
    else:
        root = tk.Tk()
        app=App(root)
        if len(sys.argv)>1: root.after(100,lambda:app.import_cap(sys.argv[1]))
        root.mainloop()
