#!/usr/bin/env python3
"""Rewrites R.swift string calls to StringsGen symbols in Swift sources.

    R.string.localizable.title()          ->  Str.title
    R.string.localizable.greeting(name)   ->  Str.greeting(name)

Usage: rswift-to-stringsgen.py [--dry-run] [--table localizable] [--namespace Str]
                               [--check StringsGen.swift] <directory>...
"""
import argparse
import collections
import pathlib
import re
import sys


def skip_string(src, i):
    """`i` is at an opening quote; returns the index after the closing one."""
    if src.startswith('"""', i):
        quote, i = '"""', i + 3
    else:
        quote, i = '"', i + 1
    while i < len(src):
        if src[i] == '\\':
            if src.startswith('(', i + 1):
                i = skip_parens(src, i + 1)
                continue
            i += 2
            continue
        if src.startswith(quote, i):
            return i + len(quote)
        i += 1
    raise ValueError('unterminated string literal')


def skip_parens(src, i):
    """`i` is at `(`; returns the index after the matching `)`."""
    depth = 0
    while i < len(src):
        c = src[i]
        if c == '"':
            i = skip_string(src, i)
            continue
        if c == '(':
            depth += 1
        elif c == ')':
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    raise ValueError('unbalanced parentheses')


class Rewriter:
    def __init__(self, table, namespace):
        self.pattern = re.compile(r'\bR\.string\.' + re.escape(table) + r'\.([A-Za-z_][A-Za-z0-9_]*)')
        self.namespace = namespace
        self.keys = set()

    def rewrite(self, src, skipped):
        out, i = [], 0
        while True:
            match = self.pattern.search(src, i)
            if not match:
                out.append(src[i:])
                return ''.join(out)
            out.append(src[i:match.start()])
            name, j = match.group(1), match.end()
            if not src.startswith('(', j):
                # A resource passed around uncalled, such as `StringResource1<String>`: its type has to change by hand.
                skipped.append(name)
                out.append(match.group(0))
                i = j
                continue
            end = skip_parens(src, j)
            args = src[j + 1:end - 1]
            if 'preferredLanguages:' in args:
                # StringsGen has no per-call language; the call stays for a manual fix.
                skipped.append(name)
                out.append(src[match.start():end])
            elif args.strip():
                self.keys.add(name)
                out.append(f'{self.namespace}.{name}({self.rewrite(args, skipped)})')
            else:
                self.keys.add(name)
                out.append(f'{self.namespace}.{name}')
            i = end


def main():
    parser = argparse.ArgumentParser(description='Rewrite R.swift string calls to StringsGen symbols.')
    parser.add_argument('directories', nargs='+', type=pathlib.Path)
    parser.add_argument('--table', default='localizable', help='R.swift table name (default: localizable)')
    parser.add_argument('--namespace', default='Str', help='StringsGen namespace (default: Str)')
    parser.add_argument('--check', type=pathlib.Path, metavar='StringsGen.swift',
                        help='generated StringsGen.swift; reports keys it does not declare')
    parser.add_argument('--dry-run', action='store_true', help='report without writing files')
    options = parser.parse_args()

    rewriter = Rewriter(options.table, options.namespace)
    changed, calls, other_resources = 0, 0, collections.Counter()
    for directory in options.directories:
        for path in sorted(directory.rglob('*.swift')):
            src = path.read_text(encoding='utf-8')
            skipped = []
            try:
                new = rewriter.rewrite(src, skipped)
            except ValueError as error:
                print(f'{path}: error: {error}, file left as is', file=sys.stderr)
                continue
            if skipped:
                print(f'{path}: warning: fix by hand: {", ".join(skipped)}')
            other_resources.update(re.findall(r'\bR\.(string\.\w+|(?!swift\b)\w+)', new))
            if new != src:
                changed += 1
                calls += len(rewriter.pattern.findall(src)) - len(skipped)
                if not options.dry_run:
                    path.write_text(new, encoding='utf-8')

    verb = 'would change' if options.dry_run else 'changed'
    print(f'{calls} calls of {len(rewriter.keys)} keys in {changed} files {verb}')
    del other_resources[f'string.{options.table}']
    if other_resources:
        print('R.swift still used for: ' + ', '.join(f'R.{name} ({count})' for name, count in sorted(other_resources.items())))
    if options.check:
        declared = set(re.findall(r'static (?:var|func) `?([A-Za-z_][A-Za-z0-9_]*)`?', options.check.read_text(encoding='utf-8')))
        missing = sorted(rewriter.keys - declared)
        if missing:
            print(f'error: not declared in {options.check.name}: {", ".join(missing)}', file=sys.stderr)
            sys.exit(1)
        print(f'all keys are declared in {options.check.name}')


if __name__ == '__main__':
    main()
