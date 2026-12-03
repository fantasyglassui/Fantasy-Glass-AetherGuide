"""Traditional Chinese, converted from zh_cn.py with OpenCC (s2twp: Taiwan wording)."""
import importlib.util, pathlib
import opencc

_spec = importlib.util.spec_from_file_location("zh_cn", pathlib.Path(__file__).with_name("zh_cn.py"))
_cn = importlib.util.module_from_spec(_spec); _spec.loader.exec_module(_cn)
_cc = opencc.OpenCC("s2twp")


def _tw(v):
    if v is None:
        return None
    if isinstance(v, str):
        # keep markup and links untouched: only convert text outside tags
        import re
        return re.sub(r"(<[^>]*>)|([^<]+)", lambda m: m.group(1) or _cc.convert(m.group(2)), v)
    if isinstance(v, dict):
        return {k: _tw(x) for k, x in v.items()}
    return v


T = [_tw(x) for x in _cn.T]
# Forever's own names and brand words stay as they are
T[2] = "語言"
JS = _tw(_cn.JS)
EXTRA = _tw(_cn.EXTRA)
