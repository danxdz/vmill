"""Compatibility entry point. Both UIs use the sibling DrawingCore."""
from pathlib import Path
import importlib.util, sys
_path=Path(__file__).resolve().parent.parent/'DrawingCore'/'Build-DraftingControl.py'
if not _path.is_file():_path=Path(__file__).resolve().parent/'DrawingCore'/'Build-DraftingControl.py'
_name='tsm_shared_drawing_control'
if _name not in sys.modules:
    _spec=importlib.util.spec_from_file_location(_name,_path)
    _module=importlib.util.module_from_spec(_spec);sys.modules[_name]=_module
    try:_spec.loader.exec_module(_module)
    except Exception:
        sys.modules.pop(_name,None)
        raise
_engine=sys.modules[_name]
globals().update({k:v for k,v in vars(_engine).items() if not k.startswith('__')})
if __name__=='__main__' and hasattr(_engine,'main'):_engine.main()
