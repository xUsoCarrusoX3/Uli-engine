/* Compatibility stubs for LuaJIT-specific symbols and LuaBitOp (`bit.*`). */

#include <stdint.h>
#include <stdio.h>
#include "lua.h"
#include "lauxlib.h"

int luaopen_jit(lua_State *L) {
    (void)L;
    return 0;
}

int luaJIT_setmode(lua_State *L, int idx, int mode) {
    (void)L;
    (void)idx;
    (void)mode;
    return 0;
}

void luaL_traceback(lua_State *L, lua_State *L1, const char *msg, int level) {
    lua_getglobal(L, "debug");
    if (lua_istable(L, -1)) {
        lua_getfield(L, -1, "traceback");
        lua_remove(L, -2);
        if (lua_isfunction(L, -1)) {
            if (L == L1) {
                lua_pushstring(L, msg ? msg : "");
                lua_pushinteger(L, level + 1);
                lua_call(L, 2, 1);
                return;
            }
            lua_pop(L, 1);
        } else {
            lua_pop(L, 1);
        }
    } else {
        lua_pop(L, 1);
    }
    lua_pushstring(L, msg ? msg : "");
}

static uint32_t tobit_arg(lua_State *L, int idx) {
    lua_Number n = luaL_checknumber(L, idx);
    int64_t i = (int64_t)n;
    return (uint32_t)i;
}

static int bit_tobit(lua_State *L) {
    lua_pushinteger(L, (int32_t)tobit_arg(L, 1));
    return 1;
}

static int bit_bnot(lua_State *L) {
    lua_pushinteger(L, (int32_t)(~tobit_arg(L, 1)));
    return 1;
}

static int bit_band(lua_State *L) {
    uint32_t r = tobit_arg(L, 1);
    int n = lua_gettop(L);
    for (int i = 2; i <= n; i++) r &= tobit_arg(L, i);
    lua_pushinteger(L, (int32_t)r);
    return 1;
}

static int bit_bor(lua_State *L) {
    uint32_t r = tobit_arg(L, 1);
    int n = lua_gettop(L);
    for (int i = 2; i <= n; i++) r |= tobit_arg(L, i);
    lua_pushinteger(L, (int32_t)r);
    return 1;
}

static int bit_bxor(lua_State *L) {
    uint32_t r = tobit_arg(L, 1);
    int n = lua_gettop(L);
    for (int i = 2; i <= n; i++) r ^= tobit_arg(L, i);
    lua_pushinteger(L, (int32_t)r);
    return 1;
}

static int bit_lshift(lua_State *L) {
    uint32_t r = tobit_arg(L, 1);
    uint32_t s = tobit_arg(L, 2) & 31;
    lua_pushinteger(L, (int32_t)(r << s));
    return 1;
}

static int bit_rshift(lua_State *L) {
    uint32_t r = tobit_arg(L, 1);
    uint32_t s = tobit_arg(L, 2) & 31;
    lua_pushinteger(L, (int32_t)(r >> s));
    return 1;
}

static int bit_arshift(lua_State *L) {
    int32_t r = (int32_t)tobit_arg(L, 1);
    uint32_t s = tobit_arg(L, 2) & 31;
    lua_pushinteger(L, (int32_t)(r >> s));
    return 1;
}

static int bit_tohex(lua_State *L) {
    uint32_t b = tobit_arg(L, 1);
    int32_t n = lua_isnone(L, 2) ? 8 : (int32_t)luaL_checkinteger(L, 2);
    const char *hexdigits = "0123456789abcdef";
    char buf[9];
    if (n < 0) { n = -n; hexdigits = "0123456789ABCDEF"; }
    if (n > 8) n = 8;
    buf[n] = '\0';
    for (int i = n - 1; i >= 0; i--) {
        buf[i] = hexdigits[b & 0xF];
        b >>= 4;
    }
    lua_pushlstring(L, buf, (size_t)n);
    return 1;
}

static const luaL_Reg bit_funcs[] = {
    {"tobit", bit_tobit},
    {"bnot", bit_bnot},
    {"band", bit_band},
    {"bor", bit_bor},
    {"bxor", bit_bxor},
    {"lshift", bit_lshift},
    {"rshift", bit_rshift},
    {"arshift", bit_arshift},
    {"tohex", bit_tohex},
    {NULL, NULL}
};

int luaopen_bit(lua_State *L) {
    luaL_register(L, "bit", bit_funcs);
    return 1;
}
