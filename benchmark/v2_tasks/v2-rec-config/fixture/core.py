"""Configuration compiler helpers."""



def deep_merge(base, over):
    return dict(over) if isinstance(over, dict) else over


def coerce_value(s):
    return s


def get_path(cfg, dotted):
    return cfg.get(dotted)


def apply_kv(cfg, items):
    return dict(cfg)


def redact(cfg):
    return cfg
