#!/usr/bin/env python3
"""Builds the next-word table from the SymSpell bigram frequency dictionary (MIT).
Each output line is "previous<TAB>next next next ...", the likeliest following words first, lines sorted by the previous word
in byte order so the keyboard can binary-search the file without parsing it. Both words must be in the keyboard's word list.
Usage: build-next.py <frequency_bigramdictionary_en_243_342.txt> <en.lex.txt> <out next.en.txt>"""
import sys
from collections import defaultdict

src, lex, out = sys.argv[1:4]
PER_WORD = 8
# Never offered unprompted (they can still be typed).
BLOCK = set("""fuck fucking fucked fucker shit shitty bitch bitches cunt cock cocks dick dicks pussy porn porno sex sexy sexual nude
naked nudes xxx anal ass asshole tits boobs slut sluts whore whores nigger niggers fag fags faggot rape raped rapist cum horny
bastard damn piss crap penis vagina breasts erotic hentai milf milfs gay lesbian lesbians bdsm fetish incest teen teens kill
suicide murder drugs viagra cialis casino gambling poker""".split())

# The source counts come from web pages, which under-use the words people type to each other. These get a lift.
PERSONAL = set("i me my you your we us our am".split())
words = set(l.split('\t')[0] for l in open(lex, encoding='utf-8') if l.strip())
table = defaultdict(list)
for line in open(src, encoding='utf-8-sig'):
    parts = line.split()
    if len(parts) != 3: continue
    a, b, n = parts[0].lower(), parts[1].lower(), int(parts[2])
    if a not in words or b not in words or b in BLOCK or a in BLOCK: continue
    if len(b) == 1 and b not in ('a', 'i'): continue
    table[a].append((n * (4 if b in PERSONAL else 1), b))
# Contractions are missing from the source list; these are written by hand.
EXTRA = {"i'm": "not going so sure a in just still", "don't": "know want have think worry forget need like",
         "can't": "wait believe be do find get see remember", "it's": "a not the just been so all ok", "i'll": "be have get do take let see call",
         "i've": "been got had never seen always done heard", "i'd": "like love be say rather have", "that's": "what a the why not all it great",
         "you're": "not the a going welcome right in so", "we're": "going not in all on here still just", "they're": "not all in going the just so here",
         "won't": "be have get do work let go", "didn't": "know have want get think see", "doesn't": "have matter work mean make seem",
         "isn't": "it a the that just", "let's": "go get do see just say", "what's": "the up new going your", "there's": "a no nothing not one more",
         "he's": "a not been the got going", "she's": "a not been the got going", "couldn't": "be find get have help", "wouldn't": "be have want do",
         "shouldn't": "be have", "haven't": "been seen had heard got", "wasn't": "a the sure there able", "aren't": "you the they we"}
for a, v in EXTRA.items():
    if a in words: table[a] = [(len(v) - i, b) for i, b in enumerate(v.split())]
with open(out, 'w', encoding='utf-8', newline='\n') as f:
    for a in sorted(table, key=lambda s: s.encode()):
        nexts = [b for _, b in sorted(table[a], key=lambda t: (-t[0], t[1]))[:PER_WORD]]
        f.write(a + '\t' + ' '.join(nexts) + '\n')
print('previous words', len(table), 'pairs', sum(min(len(v), PER_WORD) for v in table.values()))
