def parse_span(text):
    parts = text.split(":")
    return (int(parts[0]), int(parts[1]))
