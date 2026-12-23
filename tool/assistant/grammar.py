"""The rules for what the model may write about one message.

Names, amounts and descriptions can only be made of words and numbers that are
in the message, so nothing can be invented or misspelt. `lib/bank/told.dart`
builds the same rules; `grammar_cases.json` holds both to it.
"""
import json, re, sys

def quoted(text):
    return '"' + text.replace('\\', '\\\\').replace('"', '\\"') + '"'

def choices(items):
    return ' | '.join(quoted(i) for i in items)

def grammar(said):
    words, seen = [], set()
    for raw in re.split(r'[\s,;:!?()"“”=+>]+', said):
        word = raw.strip(".-*/'’")
        if not word or len(word) > 30: continue
        # "Sanas" and "Sana's" are how people write that it is Sana's.
        bare = re.sub(r"['’]s$", '', word)
        for w in (word, bare, bare[:-1] if len(bare) > 3 and bare[-1] in 'sS' and bare[0].isupper() else bare):
            if w not in seen: seen.add(w); words.append(w)
    words = words[:160]
    names = [w for w in words if w[0].isalpha()]
    numbers, had = [], set()
    for n in re.findall(r'\d[\d,]*(?:\.\d+)?(?:\s*[-+*x×/]\s*\d[\d,]*(?:\.\d+)?)*', said):
        for part in [re.sub(r'[\s,]', '', n)] + [p for p in re.split(r'[^\d.]+', n.replace(',', '')) if p]:
            if part not in had and len(part) < 24: had.add(part); numbers.append(part)
    whole = [n for n in numbers if n.isdigit() and len(n) <= 7]
    low = list(dict.fromkeys(w.lower() for w in names if len(w) > 1))
    rules = ['root ::= line ("\\n" line){0,24}',
      'line ::= refs " > " what',
      'refs ::= ref (", " ref){0,11}',
      'ref ::= ' + ' | '.join((['num ("-" num)?'] if whole else []) + (['shop'] if low else []) + ['"all"', '"rest"', '"?"']),
      'what ::= bought | ' + ('friend | ' if names else '') + ('income | ' if words else '') + 'skip | "right" | "unclear"',
      'bought ::= ("bought" | "change")' + (' (": " text)?' if words else '') + (' ("; with " names)?' if names else '') + ' ("; not me")?'
        + (' ("; each " sum)?' if numbers else '') + (' ("; " payer " pays " sum){0,8}' if numbers else '') + ' ("; ways " [0-9] [0-9]?)?'
        + (' ("; part " sum)?' if numbers else '') + (' ("; in " text)?' if words else ''),
      'skip ::= "skip"' + (' (": " text)?' if words else '')]
    if words: rules += ['income ::= "income: " text', 'text ::= word (" " word){0,9}', 'word ::= ' + choices(words)]
    if names: rules += ['friend ::= "friend: " name', 'names ::= name (", " name){0,9}', 'name ::= one (" " one)?', 'one ::= ' + choices(names)]
    if low: rules += ['shop ::= ' + choices(low)]
    if numbers: rules += ['payer ::= "me"' + (' | name' if names else ''), 'sum ::= ' + choices(numbers)]
    if whole: rules += ['num ::= ' + choices(whole)]
    return '\n'.join(rules) + '\n'

CASES = ['3 was petrol, 1,200 each with Rahul and Priya', 'hi', '5?', '1000-300 "shoes" \\o/', "6 is Sanas share of Tara's cab",
         'चाय 20', '4-7 swiggy ₹99.50', '...', '9 was 7up & chips; skip 8']
if __name__ == '__main__':
    json.dump([{'said': c, 'rules': grammar(c)} for c in CASES], sys.stdout, ensure_ascii=False, indent=1); print()
