#!/usr/bin/env python3
"""Builds the keyboard's data files from open sources (inputs in a scratch dir, outputs in Keyboard/Resources).
Sources and licences: SymSpell frequency dictionary (MIT), github/gemoji (MIT) for emoji order/categories,
Unicode CLDR annotations (Unicode licence) for emoji names and search keywords.
Usage: build-data.py <inputs dir> <out dir>"""
import json, re, sys, os

inp, out = sys.argv[1], sys.argv[2]

# --- English lexicon: word<TAB>frequency, sorted by word, top 50k, lowercase letters only (+ contractions).
words = {}
for line in open(os.path.join(inp, 'en80k.txt'), encoding='utf-8'):
    w, f = line.split()
    if re.fullmatch(r'[a-z]+', w) and (len(w) >= 2 or w in ('a', 'i')):
        words[w] = int(f)
top = sorted(words.items(), key=lambda kv: -kv[1])[:50000]
contractions = ["don't", "can't", "won't", "i'm", "i'll", "i've", "i'd", "it's", "that's", "there's", "he's", "she's", "we're",
                "they're", "you're", "isn't", "aren't", "wasn't", "weren't", "doesn't", "didn't", "couldn't", "wouldn't",
                "shouldn't", "haven't", "hasn't", "let's", "what's", "who's", "here's", "y'all", "ain't"]
d = dict(top)
base = max(d.values())
for c in contractions:
    d[c] = d.get(c.replace("'", ""), base // 50) or base // 50
with open(os.path.join(out, 'en.lex.txt'), 'w', encoding='utf-8') as f:
    for w in sorted(d):
        f.write(f'{w}\t{d[w]}\n')

# --- Emoji: emoji<TAB>category<TAB>name<TAB>keywords(|-joined)<TAB>skin(1/0), in Unicode order.
gem = json.load(open(os.path.join(inp, 'gemoji.json'), encoding='utf-8'))
cldr = json.load(open(os.path.join(inp, 'cldr-en.json'), encoding='utf-8'))['annotations']['annotations']
n = 0
with open(os.path.join(out, 'emoji.en.tsv'), 'w', encoding='utf-8') as f:
    for e in gem:
        ch = e['emoji']
        a = cldr.get(ch) or cldr.get(ch.replace('️', '')) or {}
        name = (a.get('tts') or [e['description']])[0]
        kws = list(dict.fromkeys((a.get('default') or []) + e.get('tags', []) + e.get('aliases', [])))
        f.write('\t'.join([ch, e['category'], name, '|'.join(k.replace('|', ' ') for k in kws), '1' if e.get('skin_tones') else '0']) + '\n')
        n += 1
print('words', len(d), 'emoji', n)
