#!/usr/bin/env python3
"""Signale les noms utilises sans etre declares dans un script Luau.

Un nom oublie en deplacant du code dans un module vaut nil et ne se voit qu'en jeu,
quand la ligne s'execute : ni le validateur VISE ni le chargement ne le signalent.

    python tools/noms-inconnus.py scripts/leonida_responder.luau scripts/lib/*.luau

Sortie 1 si un nom inconnu est trouve.
"""
import re
import sys

GLOBALS = set("""assert bit32 buffer coroutine error getmetatable ipairs math next newproxy pairs pcall print
rawequal rawget rawlen rawset require select setmetatable string table tonumber tostring type typeof unpack
utf8 vector vise xpcall _G _VERSION os""".split())
KEYWORDS = set("""and break do else elseif end false for function if in local nil not or repeat return then
true until while""".split())
TOKEN = re.compile(r"""
    (?P<ws>\s+|--\[(?P<eq>=*)\[.*?\](?P=eq)\]|--[^\n]*)
  | (?P<str>\[(?P<e2>=*)\[.*?\](?P=e2)\]|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|`(?:\\.|[^`\\])*`)
  | (?P<num>0[xX][0-9a-fA-F_]+|0[bB][01_]+|(?:\d[\d_]*\.?[\d_]*|\.\d[\d_]*)(?:[eE][+-]?\d+)?)
  | (?P<name>[A-Za-z_]\w*)
  | (?P<op>\.\.\.|\.\.=|//=|\.\.|==|~=|<=|>=|//|::|->|\+=|-=|\*=|/=|%=|\^=|[-+*/%^\#<>=(){}\[\];:,.?|&@])
""", re.X | re.S)
BINARY = {"+", "-", "*", "/", "//", "%", "^", "..", "==", "~=", "<", ">", "<=", ">=", "and", "or"}
ASSIGN = {"=", "+=", "-=", "*=", "/=", "//=", "%=", "^=", "..="}


class Parser:
    def __init__(self, path, src):
        self.path, self.toks, self.i, self.scopes, self.found = path, [], 0, [set()], []
        pos, line = 0, 1
        while pos < len(src):
            m = TOKEN.match(src, pos)
            if not m:
                raise SyntaxError(f"{path}:{line}: caractere inattendu {src[pos]!r}")
            kind = m.lastgroup if m.lastgroup not in ("eq", "e2") else ("ws" if m["ws"] else "str")
            if m["ws"] is None:
                self.toks.append(("str" if m["str"] is not None else kind, m[0], line))
            line += m[0].count("\n")
            pos = m.end()
        self.toks.append(("eof", "<fin>", line))

    # -- jetons
    def val(self, k=0):
        t = self.toks[min(self.i + k, len(self.toks) - 1)]
        return t[1] if t[0] != "str" else "<str>"

    def kind(self, k=0):
        return self.toks[min(self.i + k, len(self.toks) - 1)][0]

    def next(self):
        t = self.toks[self.i]
        self.i += 1
        return t[1]

    def accept(self, v):
        if self.val() == v:
            self.i += 1
            return True
        return False

    def expect(self, v):
        if not self.accept(v):
            raise SyntaxError(f"{self.path}:{self.toks[self.i][2]}: '{v}' attendu, '{self.val()}' lu")

    def name(self):
        if self.kind() != "name":
            raise SyntaxError(f"{self.path}:{self.toks[self.i][2]}: nom attendu, '{self.val()}' lu")
        return self.next()

    # -- noms
    def use(self, n, line):
        if n not in GLOBALS and not any(n in s for s in self.scopes):
            self.found.append((line, n))

    def declare(self, n):
        self.scopes[-1].add(n)

    # -- types : lus et ignores
    def simple_type(self):
        v = self.val()
        if v == "(":
            self.balanced("(", ")")
            if self.accept("->"):
                self.type()
        elif v == "{":
            self.balanced("{", "}")
        elif v == "<":
            self.balanced("<", ">")
            self.simple_type()
        elif v == "...":
            self.next()
            self.type()
        else:
            self.next()
            while self.accept("."):
                self.name()
            if v == "typeof":
                self.balanced("(", ")")
            elif self.val() == "<":
                self.balanced("<", ">")
        while self.accept("?"):
            pass

    def balanced(self, a, b):
        self.expect(a)
        depth = 1
        while depth:
            v = self.next()
            depth += (v == a) - (v == b)
            if v == "<fin>":
                raise SyntaxError(f"{self.path}: '{b}' manquant")

    def type(self):
        self.accept("|")
        self.simple_type()
        while self.val() in ("|", "&"):
            self.next()
            self.simple_type()

    # -- expressions
    def explist(self):
        self.expr()
        while self.accept(","):
            self.expr()

    def expr(self):
        while self.val() in ("-", "not", "#"):
            self.next()
        self.simple_expr()
        while self.accept("::"):
            self.type()
        if self.val() in BINARY and self.kind() != "str":
            self.next()
            self.expr()

    def simple_expr(self):
        k, v = self.kind(), self.val()
        if k in ("num", "str") or v in ("nil", "true", "false", "..."):
            self.next()
            while v == "<str>" and self.val() in (":", "["):
                self.suffix()
        elif v == "function":
            self.next()
            self.body(False)
        elif v == "{":
            self.table()
        elif v == "if":
            self.next()
            self.expr()
            self.expect("then")
            self.expr()
            while self.accept("elseif"):
                self.expr()
                self.expect("then")
                self.expr()
            self.expect("else")
            self.expr()
        else:
            self.primary()

    def table(self):
        self.expect("{")
        while not self.accept("}"):
            if self.accept("["):
                self.expr()
                self.expect("]")
                self.expect("=")
            elif self.kind() == "name" and self.val(1) == "=" and self.val() not in KEYWORDS:
                self.next()
                self.next()
            self.expr()
            if not self.accept(","):
                self.accept(";")

    def suffix(self):
        v = self.val()
        if v == ".":
            self.next()
            self.name()
        elif v == "[":
            self.next()
            self.expr()
            self.expect("]")
        elif v == ":":
            self.next()
            self.name()
        elif v == "(":
            self.next()
            if not self.accept(")"):
                self.explist()
                self.expect(")")
        elif v == "{":
            self.table()
        elif v == "<str>":
            self.next()
        else:
            return False
        return True

    def primary(self):
        if self.accept("("):
            self.expr()
            self.expect(")")
        else:
            line = self.toks[self.i][2]
            n = self.name()
            if n in KEYWORDS:
                raise SyntaxError(f"{self.path}:{line}: expression attendue, '{n}' lu")
            self.use(n, line)
        while self.suffix():
            pass

    def body(self, method):
        self.scopes.append({"self"} if method else set())
        if self.val() == "<":
            self.balanced("<", ">")
        self.expect("(")
        while not self.accept(")"):
            if not self.accept("..."):
                self.declare(self.name())
            if self.accept(":"):
                self.type()
            self.accept(",")
        if self.accept(":"):
            self.type()
        self.block()
        self.expect("end")
        self.scopes.pop()

    # -- instructions
    def scoped(self, names=()):
        self.scopes.append(set(names))
        self.block()
        self.scopes.pop()

    def block(self):
        while self.val() not in ("end", "else", "elseif", "until", "<fin>"):
            self.statement()

    def typed_names(self):
        out = []
        while True:
            out.append(self.name())
            if self.accept(":"):
                self.type()
            if not self.accept(","):
                return out

    def statement(self):
        v = self.val()
        if v == ";":
            self.next()
        elif v == "local":
            self.next()
            if self.accept("function"):
                self.declare(self.name())
                self.body(False)
            else:
                names = self.typed_names()
                if self.accept("="):
                    self.explist()
                for n in names:
                    self.declare(n)
        elif v == "function":
            self.next()
            line = self.toks[self.i][2]
            self.use(self.name(), line)
            method = False
            while self.val() in (".", ":"):
                method = self.next() == ":"
                self.name()
            self.body(method)
        elif v == "if":
            self.next()
            self.expr()
            self.expect("then")
            self.scoped()
            while self.accept("elseif"):
                self.expr()
                self.expect("then")
                self.scoped()
            if self.accept("else"):
                self.scoped()
            self.expect("end")
        elif v == "while":
            self.next()
            self.expr()
            self.expect("do")
            self.scoped()
            self.expect("end")
        elif v == "do":
            self.next()
            self.scoped()
            self.expect("end")
        elif v == "for":
            self.next()
            names = self.typed_names()
            if not self.accept("="):
                self.expect("in")
            self.explist()
            self.expect("do")
            self.scoped(names)
            self.expect("end")
        elif v == "repeat":
            self.next()
            self.scopes.append(set())
            self.block()
            self.expect("until")
            self.expr()
            self.scopes.pop()
        elif v == "return":
            self.next()
            if self.val() not in ("end", "else", "elseif", "until", "<fin>", ";"):
                self.explist()
        elif v == "break" or (v == "continue" and self.val(1) not in ("(", ".", "=", "[", ":")):
            self.next()
        elif v in ("type", "export") and self.kind(1) == "name" and self.val(1) not in KEYWORDS:
            self.accept("export")
            self.next()
            self.name()
            if self.val() == "<":
                self.balanced("<", ">")
            self.expect("=")
            self.type()
        else:
            self.primary()
            while self.accept(","):
                self.primary()
            if self.val() in ASSIGN:
                self.next()
                self.explist()


def check(path):
    with open(path, encoding="utf-8-sig") as f:
        p = Parser(path, f.read())
    p.block()
    if p.val() != "<fin>":
        raise SyntaxError(f"{path}:{p.toks[p.i][2]}: '{p.val()}' en trop")
    return p.found


def main(paths):
    bad = 0
    for path in paths:
        try:
            found = check(path)
        except SyntaxError as e:
            print(e)
            bad += 1
            continue
        for line, n in found:
            print(f"{path}:{line}: nom inconnu '{n}'")
            bad += 1
    print(f"Noms : {len(paths)} fichier(s), {bad} inconnu(s)")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
