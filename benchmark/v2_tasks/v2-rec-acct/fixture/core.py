"""Account helpers."""



def add_balance(bal, acct, delta):
    return dict(bal)


def transfer(bal, src, dst, amount):
    return dict(bal), True


def apply_idempotent(bal, seen, tx_id, acct, delta):
    return add_balance(bal, acct, delta), set(seen)


def net_change(entries):
    return 0


def fmt_cents(cents):
    return str(cents)
