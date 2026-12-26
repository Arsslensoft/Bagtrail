"""The item model as the app runs it: how a name is cut up, the network, and
its file. mobile/lib/features/customs/item_model.dart does the same steps, and
the golden scores measure.py writes hold the two together.

A name is folded and cut into words, and each word into its pieces of three
to five letters. Each piece is a row of a table, and their mean is what the
network knows of the word, so that a word it never saw still says something.
Two small transformer layers then read the words together: "orange" is a
fruit, and "orange scarf" isn't.

Needs only numpy. train.py, on the GPU, trains the same network in PyTorch.
"""

import re
import struct
import sys
import unicodedata

import numpy as np

ROWS = 1 << 17
EMBED = 64
WIDTH = 128
HEADS = 4
INNER = 256
LAYERS = 2
MOST = 20  # Words read, from the start of a name.

# ---------------------------------------------------------------------------
# Text
# ---------------------------------------------------------------------------

_accents = re.compile("[\u0300-\u036f]")
_digits = re.compile(r"\d+")


def _marks():
    """The marks that sit on or beside a letter, as in Hindi, for a pattern."""
    out, start = [], None
    for code in range(0x370, 0x110000):
        inside = unicodedata.category(chr(code))[0] == "M"
        if inside and start is None:
            start = code
        elif not inside and start is not None:
            out.append(f"\\U{start:08x}-\\U{code - 1:08x}")
            start = None
    return "".join(out)


_word = re.compile(rf"(?:[^\W_]|[{_marks()}])+")
# Written without spaces: each sign counts as a word.
_sign = re.compile("[\u3005-\u3007\u3040-\u30ff\u31f0-\u31ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\U00020000-\U0003ffff]")


def fold(text):
    return _accents.sub("", unicodedata.normalize("NFKD", text.lower()))


def fnv(text):
    value = 0x811C9DC5
    for byte in text.encode("utf-8"):
        value = ((value ^ byte) * 0x01000193) & 0xFFFFFFFF
    return value


def words(folded):
    """The words of a folded name. A sign of Chinese or Japanese is one, and
    comes with its neighbours: (the sign before, the sign and the two after)."""
    found = []
    for match in _word.finditer(folded):
        text = match[0]
        start = 0
        for i, letter in enumerate(text):
            if _sign.match(letter):
                if start < i:
                    found.append(text[start:i])
                before = text[i - 1] if i and _sign.match(text[i - 1]) else ""
                after = ""
                for near in text[i + 1 : i + 3]:
                    if not _sign.match(near):
                        break
                    after += near
                found.append((before, letter + after))
                start = i + 1
            if len(found) >= MOST:
                return found[:MOST]
        if start < len(text):
            found.append(text[start:])
        if len(found) >= MOST:
            return found[:MOST]
    return found


def pieces(word):
    """The table rows of one word, each once."""
    if isinstance(word, tuple):
        before, text = word
        parts = [f"s {text[:size]}" for size in range(1, len(text) + 1)]
        if before:
            parts.append(f"b {before}{text[0]}")
    else:
        plain = _digits.sub("0", word)
        marked = f"<{plain}>"
        parts = [f"w {word}"]
        if plain != word:
            parts.append(f"w {plain}")
        # A piece as long as the word says nothing the word doesn't.
        parts += [marked[at : at + size] for size in (3, 4, 5) if size < len(marked) for at in range(len(marked) - size + 1)]
    return list(dict.fromkeys(fnv(part) % ROWS for part in parts))


# ---------------------------------------------------------------------------
# The network
# ---------------------------------------------------------------------------


def shapes(outputs):
    """The network's numbers after the table, in the file's order: matrices as
    (from, to), which are rounded to int8, and rows of plain floats."""
    yield "project.weight", (EMBED, WIDTH)
    yield "project.bias", (WIDTH,)
    yield "place", (MOST + 1, WIDTH)  # The first place is where the answer is read.
    for i in range(LAYERS):
        yield f"layers.{i}.norm1.weight", (WIDTH,)
        yield f"layers.{i}.norm1.bias", (WIDTH,)
        for name in ("query", "key", "value", "join"):
            yield f"layers.{i}.{name}.weight", (WIDTH, WIDTH)
            yield f"layers.{i}.{name}.bias", (WIDTH,)
        yield f"layers.{i}.norm2.weight", (WIDTH,)
        yield f"layers.{i}.norm2.bias", (WIDTH,)
        yield f"layers.{i}.up.weight", (WIDTH, INNER)
        yield f"layers.{i}.up.bias", (INNER,)
        yield f"layers.{i}.down.weight", (INNER, WIDTH)
        yield f"layers.{i}.down.bias", (WIDTH,)
    yield "norm.weight", (WIDTH,)
    yield "norm.bias", (WIDTH,)
    yield "out.weight", (WIDTH, outputs)
    yield "out.bias", (outputs,)


def _rounded(name, shape):
    return name.endswith(".weight") and len(shape) == 2


def _norm(x, gain, bias):
    x = x - x.mean(-1, keepdims=True)
    return x / np.sqrt((x * x).mean(-1, keepdims=True) + 1e-5) * gain + bias


class Reader:
    """names: what each score is about. thresholds: the least of each that
    counts. table: ROWS x EMBED. numbers: the arrays shapes() lists."""

    def __init__(self, names, thresholds, table, numbers):
        self.names, self.thresholds, self.table, self.numbers = list(names), np.asarray(thresholds, np.float32), table, numbers
        self._known = {}

    def _vector(self, word):
        found = self._known.get(word)
        if found is None:
            found = self._known[word] = self.table[pieces(word)].mean(0)
        return found

    def logits(self, text):
        n = self.numbers
        read = words(fold(text))
        x = n["place"][: len(read) + 1].copy()
        if read:
            x[1:] += np.stack([self._vector(word) for word in read]) @ n["project.weight"] + n["project.bias"]
        length, size = len(x), WIDTH // HEADS
        for i in range(LAYERS):
            part = {key.split(".", 2)[2]: value for key, value in n.items() if key.startswith(f"layers.{i}.")}
            y = _norm(x, part["norm1.weight"], part["norm1.bias"])
            q, k, v = ((y @ part[f"{name}.weight"] + part[f"{name}.bias"]).reshape(length, HEADS, size).transpose(1, 0, 2) for name in ("query", "key", "value"))
            weights = q @ k.transpose(0, 2, 1) / np.sqrt(size)
            weights = np.exp(weights - weights.max(-1, keepdims=True))
            weights /= weights.sum(-1, keepdims=True)
            x = x + (weights @ v).transpose(1, 0, 2).reshape(length, WIDTH) @ part["join.weight"] + part["join.bias"]
            y = _norm(x, part["norm2.weight"], part["norm2.bias"])
            x = x + np.maximum(y @ part["up.weight"] + part["up.bias"], 0) @ part["down.weight"] + part["down.bias"]
        return _norm(x[0], n["norm.weight"], n["norm.bias"]) @ n["out.weight"] + n["out.bias"]

    def scores(self, texts):
        return 1 / (1 + np.exp(-np.clip(np.stack([self.logits(text) for text in texts]), -60, 60)))

    def found(self, texts):
        return [{self.names[i] for i in np.flatnonzero(row >= self.thresholds)} for row in self.scores(texts)]


# ---------------------------------------------------------------------------
# Its file
# ---------------------------------------------------------------------------


def _small(matrix, axis):
    """As int8, with a scale for each row (axis 1) or column (axis 0)."""
    scale = (np.maximum(np.abs(matrix).max(axis=axis, keepdims=True), 1e-9) / 127).astype(np.float32)
    return np.round(matrix / scale).astype(np.int8), scale


def save(path, reader):
    """Writes the file, and returns the reader as the app will have it.

    "BTIM", then as little-endian numbers: version 2, rows, embed, width,
    heads, inner, layers, words, outputs, and the length of the names that
    follow; a threshold for each output; the table's scales and int8 rows;
    then the arrays of shapes(). A matrix is a scale for each column, then
    int8. All else is float32.
    """
    names = ",".join(reader.names).encode()
    names += b" " * (-len(names) % 4)  # The numbers after it start at a multiple of four.
    out = bytearray(b"BTIM" + struct.pack("<10I", 2, ROWS, EMBED, WIDTH, HEADS, INNER, LAYERS, MOST, len(reader.names), len(names)) + names)
    out += reader.thresholds.astype("<f4").tobytes()
    small, scale = _small(reader.table, 1)
    out += scale.astype("<f4").tobytes() + small.tobytes()
    numbers = {}
    for name, shape in shapes(len(reader.names)):
        array = np.asarray(reader.numbers[name], np.float32)
        assert array.shape == shape, (name, array.shape, shape)
        if _rounded(name, shape):
            rounded, column = _small(array, 0)
            out += column.astype("<f4").tobytes() + rounded.tobytes()
            out += bytes(-len(out) % 4)
            array = rounded * column
        else:
            out += array.astype("<f4").tobytes()
        numbers[name] = array
    path.write_bytes(out)
    return Reader(reader.names, reader.thresholds, small * scale, numbers)


def load(path):
    data = path.read_bytes()
    version, rows, embed, width, heads, inner, layers, most, outputs, length = struct.unpack_from("<10I", data, 4)
    if data[:4] != b"BTIM" or (version, rows, embed, width, heads, inner, layers, most) != (2, ROWS, EMBED, WIDTH, HEADS, INNER, LAYERS, MOST):
        sys.exit(f"{path} is another kind of model")
    at = 44

    def take(shape, kind="<f4"):
        nonlocal at
        array = np.frombuffer(data, kind, int(np.prod(shape)), at).reshape(shape)
        at += array.nbytes
        return array

    names = bytes(take((length,), "u1")).decode().rstrip().split(",")
    thresholds = take((outputs,))
    scale = take((rows, 1))
    table = take((rows, embed), "i1") * scale
    numbers = {}
    for name, shape in shapes(outputs):
        if _rounded(name, shape):
            column = take((1, shape[1]))
            numbers[name] = take(shape, "i1") * column
            at += -at % 4
        else:
            numbers[name] = take(shape)
    assert at == len(data), (at, len(data))
    return Reader(names, thresholds, table, numbers)
