"""Conservative English inflections for indexed vocabulary and transcript matching."""
import re

# These irregular forms are deliberately explicit: they must not be guessed from a
# similar-looking word or treated as a synonym/derivation of the target lemma.
IRREGULAR_NOUNS = {
    "man": ("men",), "woman": ("women",), "person": ("people", "persons"), "child": ("children",),
    "mouse": ("mice",), "tooth": ("teeth",), "foot": ("feet",), "goose": ("geese",),
    "ox": ("oxen",), "sheep": ("sheep",), "deer": ("deer",), "fish": ("fish", "fishes"),
    "knife": ("knives",), "life": ("lives",), "leaf": ("leaves",), "shelf": ("shelves",),
    "loaf": ("loaves",), "wolf": ("wolves",), "half": ("halves",), "calf": ("calves",),
    "thief": ("thieves",), "wife": ("wives",), "hero": ("heroes",), "potato": ("potatoes",),
    "tomato": ("tomatoes",), "echo": ("echoes",), "analysis": ("analyses",),
    "crisis": ("crises",), "basis": ("bases",), "thesis": ("theses",),
    "phenomenon": ("phenomena",), "criterion": ("criteria",), "datum": ("data",),
    "medium": ("media", "mediums"), "index": ("indices", "indexes"), "matrix": ("matrices",),
    "axis": ("axes",), "cactus": ("cacti", "cactuses"), "series": ("series",), "species": ("species",),
}
IRREGULAR_VERBS = {
    "be": ("am", "is", "are", "was", "were", "been", "being"), "have": ("has", "had", "having"),
    "do": ("does", "did", "done", "doing"), "go": ("goes", "went", "gone", "going"),
    "come": ("comes", "came", "coming"), "see": ("sees", "saw", "seen", "seeing"),
    "eat": ("eats", "ate", "eaten", "eating"), "drink": ("drinks", "drank", "drunk", "drinking"),
    "run": ("runs", "ran", "running"), "sit": ("sits", "sat", "sitting"), "stand": ("stands", "stood", "standing"),
    "lie": ("lies", "lay", "lain", "lied", "lying"), "lay": ("lays", "laid", "laying"),
    "wear": ("wears", "wore", "worn", "wearing"), "take": ("takes", "took", "taken", "taking"),
    "give": ("gives", "gave", "given", "giving"), "make": ("makes", "made", "making"),
    "write": ("writes", "wrote", "written", "writing"), "read": ("reads", "reading"),
    "speak": ("speaks", "spoke", "spoken", "speaking"), "find": ("finds", "found", "finding"),
    "hold": ("holds", "held", "holding"), "keep": ("keeps", "kept", "keeping"),
    "leave": ("leaves", "left", "leaving"), "bring": ("brings", "brought", "bringing"),
    "buy": ("buys", "bought", "buying"), "sell": ("sells", "sold", "selling"),
    "think": ("thinks", "thought", "thinking"), "teach": ("teaches", "taught", "teaching"),
    "catch": ("catches", "caught", "catching"), "choose": ("chooses", "chose", "chosen", "choosing"),
    "break": ("breaks", "broke", "broken", "breaking"), "fall": ("falls", "fell", "fallen", "falling"),
    "rise": ("rises", "rose", "risen", "rising"), "raise": ("raises", "raised", "raising"),
    "grow": ("grows", "grew", "grown", "growing"), "draw": ("draws", "drew", "drawn", "drawing"),
    "throw": ("throws", "threw", "thrown", "throwing"), "fly": ("flies", "flew", "flown", "flying"),
    "swim": ("swims", "swam", "swum", "swimming"), "drive": ("drives", "drove", "driven", "driving"),
    "ride": ("rides", "rode", "ridden", "riding"), "cut": ("cuts", "cutting"), "put": ("puts", "putting"),
    "set": ("sets", "setting"), "hit": ("hits", "hitting"), "shut": ("shuts", "shutting"), "split": ("splits", "splitting"),
    "spread": ("spreads", "spreading"), "build": ("builds", "built", "building"),
    "bend": ("bends", "bent", "bending"), "send": ("sends", "sent", "sending"),
    "spend": ("spends", "spent", "spending"), "lend": ("lends", "lent", "lending"),
    "hang": ("hangs", "hung", "hanging"), "light": ("lights", "lit", "lighted", "lighting"),
    "shine": ("shines", "shone", "shined", "shining"), "shake": ("shakes", "shook", "shaken", "shaking"),
    "freeze": ("freezes", "froze", "frozen", "freezing"), "steal": ("steals", "stole", "stolen", "stealing"),
    "tear": ("tears", "tore", "torn", "tearing"), "wake": ("wakes", "woke", "woken", "waking"),
    "sleep": ("sleeps", "slept", "sleeping"), "feel": ("feels", "felt", "feeling"),
    "hear": ("hears", "heard", "hearing"), "meet": ("meets", "met", "meeting"),
    "pay": ("pays", "paid", "paying"), "say": ("says", "said", "saying"),
    "tell": ("tells", "told", "telling"), "learn": ("learns", "learned", "learnt", "learning"),
    "lose": ("loses", "lost", "losing"), "forget": ("forgets", "forgot", "forgotten", "forgetting"),
    "understand": ("understands", "understood", "understanding"), "lead": ("leads", "led", "leading"),
    "mean": ("means", "meant", "meaning"), "win": ("wins", "won", "winning"),
    "begin": ("begins", "began", "begun", "beginning"), "become": ("becomes", "became", "becoming"),
    "hide": ("hides", "hid", "hidden", "hiding"), "bind": ("binds", "bound", "binding"),
    "stick": ("sticks", "stuck", "sticking"), "strike": ("strikes", "struck", "stricken", "striking"),
    "sweep": ("sweeps", "swept", "sweeping"), "sink": ("sinks", "sank", "sunk", "sinking"),
    "seek": ("seeks", "sought", "seeking"), "beat": ("beats", "beaten", "beating"),
    "bleed": ("bleeds", "bled", "bleeding"), "blow": ("blows", "blew", "blown", "blowing"),
    "feed": ("feeds", "fed", "feeding"), "forbid": ("forbids", "forbade", "forbidden", "forbidding"),
    "grind": ("grinds", "ground", "grinding"), "sow": ("sows", "sowed", "sown", "sowing"),
}
DOUBLE = set("stop plan step drop clip flip slip skip shop hop clap grab rub fit trim drag hug stir pat nod tap wrap admit commit permit submit occur refer prefer regret equip control compel repel transfer propel excel format blot plot spot chat knit split".split())


def third_person(word: str) -> str:
    if len(word) > 1 and word.endswith("y") and word[-2] not in "aeiou":
        return word[:-1] + "ies"
    if word.endswith(("s", "sh", "ch", "x", "z")):
        return word + "es"
    return word + "s"


def verb_forms(word: str) -> tuple[str, ...]:
    if word in IRREGULAR_VERBS:
        return IRREGULAR_VERBS[word]
    if word.endswith("ie"):
        ing = word[:-2] + "ying"
    elif word.endswith("e") and not word.endswith(("ee", "oe", "ye")):
        ing = word[:-1] + "ing"
    elif word.endswith("ic"):
        ing = word + "king"
    elif word in DOUBLE:
        ing = word + word[-1] + "ing"
    else:
        ing = word + "ing"
    if word.endswith("e"):
        past = word + "d"
    elif len(word) > 1 and word.endswith("y") and word[-2] not in "aeiou":
        past = word[:-1] + "ied"
    elif word.endswith("ic"):
        past = word + "ked"
    elif word in DOUBLE:
        past = word + word[-1] + "ed"
    else:
        past = word + "ed"
    return third_person(word), past, ing


def inflect(lemma: str, parts_of_speech: str) -> tuple[str, ...]:
    if not re.fullmatch(r"[a-z]+", lemma):
        return ()
    pos = set(parts_of_speech.split("/"))
    forms = set()
    if "n" in pos:
        forms.update(IRREGULAR_NOUNS.get(lemma, (third_person(lemma),)))
    if pos & {"v", "vt", "vi"}:
        forms.update(verb_forms(lemma))
    forms.discard(lemma)
    return tuple(sorted(forms))


def form_matches(text: str, forms: tuple[str, ...]) -> list[re.Match[str]]:
    patterns = []
    for form in sorted(set(forms), key=len, reverse=True):
        if form:
            patterns.append(r"\s+".join(re.escape(token) for token in form.split()))
    if not patterns:
        return []
    pattern = r"(?<![\w])(?:" + "|".join(patterns) + r")(?![\w])"
    return list(re.finditer(pattern, text, re.IGNORECASE))


def match_forms(text: str, forms: tuple[str, ...]) -> list[str]:
    """Return verbatim matches; aliases are not accepted as word usage."""
    return list(dict.fromkeys(match.group() for match in form_matches(text, forms)))


def evidence_has_form(transcript: str, evidence: str, forms: tuple[str, ...]) -> bool:
    # Check boundaries in the entire answer, not in a model-selected substring.
    # For example, evidence 'a path' is a substring of 'a pathway' but is not a
    # complete path occurrence in that answer.
    if not evidence:
        return False
    matches = form_matches(transcript, forms)
    return any(start.start() <= match.start() and match.end() <= start.end()
               for start in re.finditer(re.escape(evidence), transcript) for match in matches)
