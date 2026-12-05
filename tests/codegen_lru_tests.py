c = LRUCache(2)
c.put(1, 1)
c.put(2, 2)
assert c.get(1) == 1, "get existing"
c.put(3, 3)
assert c.get(2) == -1, "evict least recently used"
c.put(4, 4)
assert c.get(1) == -1, "evict oldest"
assert c.get(3) == 3, "keep recent"
assert c.get(4) == 4, "keep newest"
c2 = LRUCache(1)
c2.put(1, 10)
c2.put(1, 20)
assert c2.get(1) == 20, "update in place"
c3 = LRUCache(2)
c3.put(1, 1)
c3.put(2, 2)
c3.get(1)
c3.put(3, 3)
assert c3.get(1) == 1, "recently used survives"
assert c3.get(2) == -1, "LRU evicted"
