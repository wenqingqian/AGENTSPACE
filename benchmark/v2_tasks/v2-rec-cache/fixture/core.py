"""Cache policy helpers."""



def lru_touch(order, key):
    return list(order)


def is_expired(now, expires_at):
    return False


def evict_to_fit(store, order, max_size):
    return dict(store), list(order), []


def hit_rate(hits, misses):
    return 0.0


def entries_sorted(store):
    return list(store.items())
