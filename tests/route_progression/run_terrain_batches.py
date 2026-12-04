#!/usr/bin/env python3
"""Syntax-check all Lua files and run regression.lua against a merged addon tree.
Uses a system Lua 5.4 shared library, no third-party Python dependencies.
Usage: python tests/run.py /path/to/merged/AddOns
"""
import ctypes as C, ctypes.util, pathlib, sys
root=pathlib.Path(sys.argv[1]).resolve()
lib=ctypes.util.find_library('lua5.4')
if not lib: raise SystemExit('Lua 5.4 shared library required')
lua=C.CDLL(lib)
for name,args,ret in [('luaL_newstate',[],C.c_void_p),('luaL_openlibs',[C.c_void_p],None),('luaL_loadfilex',[C.c_void_p,C.c_char_p,C.c_char_p],C.c_int),('luaL_loadstring',[C.c_void_p,C.c_char_p],C.c_int),('lua_pcallk',[C.c_void_p,C.c_int,C.c_int,C.c_int,C.c_longlong,C.c_void_p],C.c_int),('lua_tolstring',[C.c_void_p,C.c_int,C.c_void_p],C.c_char_p),('lua_settop',[C.c_void_p,C.c_int],None),('lua_close',[C.c_void_p],None)]:
 f=getattr(lua,name); f.argtypes=args; f.restype=ret
s=lua.luaL_newstate(); lua.luaL_openlibs(s)
def check(rc):
 if rc: raise RuntimeError(lua.lua_tolstring(s,-1,None).decode(errors='replace'))
def execute(src):
 check(lua.luaL_loadstring(s,src.encode())); check(lua.lua_pcallk(s,0,0,0,0,None))
try:
 files=sorted(root.glob('AetherGuide*/**/*.lua'))
 for f in files:
  check(lua.luaL_loadfilex(s,str(f).encode(),None)); lua.lua_settop(s,0)
 print(f'Syntax: {len(files)} Lua files passed',flush=True)
 import json
 execute('ROOT='+json.dumps(str(root))+'; TEST_DIR='+json.dumps(str(pathlib.Path(__file__).resolve().parent))+'; '+('AUDIT_PATH='+json.dumps(str(pathlib.Path(sys.argv[2]).resolve()))+'; ' if len(sys.argv)>2 else '')+'dofile('+json.dumps(str(pathlib.Path(__file__).with_name('terrain_batches.lua')))+')')
finally: lua.lua_close(s)
