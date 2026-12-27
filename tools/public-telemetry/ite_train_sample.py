"""Bounded, deterministic sample of eligible ITE training events only."""
import hashlib
import heapq
import re

CAP = 4096
WORD = re.compile(r"[a-z]+")


def priority(ordinal):
    return int.from_bytes(hashlib.sha256(f"ite-train-retrieval-v1:{ordinal}".encode()).digest(), "big")


class TrainSample:
    def __init__(self, limit=CAP):
        if not 1 <= limit <= CAP:
            raise ValueError("invalid sample limit")
        self.limit = limit
        self.eligible = 0
        self._heap = []

    def observe(self, role, split, typed, output, expected):
        if role != "ac" or split != "train":
            return
        if not (3 <= len(typed) <= 32 and 1 <= len(expected) <= 32
                and WORD.fullmatch(typed) and WORD.fullmatch(expected)):
            return
        ordinal = self.eligible
        self.eligible += 1
        item = (-priority(ordinal), -ordinal, typed, expected)
        if len(self._heap) < self.limit:
            heapq.heappush(self._heap, item)
        elif item[:2] > self._heap[0][:2]:
            heapq.heapreplace(self._heap, item)

    def words(self):
        return [{"typed": typed, "intended": intended}
                for _, _, typed, intended in sorted(self._heap, key=lambda item: -item[1])]
