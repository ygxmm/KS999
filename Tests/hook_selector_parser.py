"""Lexically collect Logos %hook methods; do not evaluate preprocessor branches.

Return a list (not a set) of (hook class, selector) pairs. Both + and - methods
use the same key deliberately, preserving the UI contract's existing semantics.
This is a source contract parser, not a Logos/Objective-C compiler.
"""
import re

_IDENTIFIER = re.compile(r'[A-Za-z_][A-Za-z0-9_]*\Z')
_TOKEN = re.compile(
    r'//[^\n]*|/\*[\s\S]*?\*/|'
    r'"(?:\\[\s\S]|[^"\\])*"|'
    r"'(?:\\[\s\S]|[^'\\])*'|"
    r'%[A-Za-z_][A-Za-z0-9_]*|[A-Za-z_][A-Za-z0-9_]*|\S'
)
_CLOSE = {'(': ')', '[': ']', '{': '}'}


def _after_balanced(tokens, start):
    closers = [_CLOSE[tokens[start]]]
    for index in range(start + 1, len(tokens)):
        token = tokens[index]
        if token in _CLOSE:
            closers.append(_CLOSE[token])
        elif token in _CLOSE.values():
            if token != closers.pop():
                raise ValueError('Mismatched delimiter in Hook source')
            if not closers:
                return index + 1
    raise ValueError('Unterminated delimiter in Hook source')


def _method_selector(tokens, start):
    # Skip the complete return type, including nested block/function types.
    index = _after_balanced(tokens, start + 1)
    if index == len(tokens) or not _IDENTIFIER.fullmatch(tokens[index]):
        raise ValueError('Missing selector after Hook return type')
    no_argument_selector = tokens[index]
    labels = []
    while index < len(tokens):
        token = tokens[index]
        if token in ('{', ';'):
            return (''.join(label + ':' for label in labels)
                    if labels else no_argument_selector), index
        if token in ('(', '['):
            # Colons inside parameter types/attributes are not selector labels.
            index = _after_balanced(tokens, index)
            continue
        if token in (')', ']', '}') or token.startswith('%'):
            raise ValueError('Unterminated Hook method signature')
        if token == ':':
            if not _IDENTIFIER.fullmatch(tokens[index - 1]):
                raise ValueError('Missing Hook selector label')
            labels.append(tokens[index - 1])
        index += 1
    raise ValueError('Unterminated Hook method signature')


def parse_hook_selectors(source):
    """Read full signatures in %hook scopes, ignoring comments and method bodies.

    %group scopes are tracked separately. Parse each file independently so scope
    cannot leak between files. Invalid delimiters/unclosed scopes fail explicitly.
    """
    tokens = [match.group() for match in _TOKEN.finditer(source)
              if not match.group().startswith(('//', '/*'))]
    scopes = []
    hooks = []
    index = 0
    while index < len(tokens):
        token = tokens[index]
        if token in ('%group', '%hook'):
            if index + 1 == len(tokens) or not _IDENTIFIER.fullmatch(tokens[index + 1]):
                raise ValueError('Missing name after ' + token)
            if token == '%hook' and any(scope[0] == '%hook' for scope in scopes):
                raise ValueError('Nested %hook scope')
            scopes.append((token, tokens[index + 1]))
            index += 2
        elif token == '%end':
            if not scopes:
                raise ValueError('Unmatched %end')
            scopes.pop()
            index += 1
        elif (scopes and scopes[-1][0] == '%hook' and token in ('+', '-')
              and index + 1 < len(tokens) and tokens[index + 1] == '('):
            selector, index = _method_selector(tokens, index)
            hooks.append((scopes[-1][1], selector))
        elif token in _CLOSE:
            # Skip implementations/ctors, including nested blocks, and literals
            # already tokenized atomically above; their text cannot fake a hook.
            index = _after_balanced(tokens, index)
        else:
            index += 1
    if scopes:
        raise ValueError('Unterminated Logos scope: ' + scopes[-1][1])
    return hooks
