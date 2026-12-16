# ledger

CSV bank-statement import and ledger report engine for Python 3.8+
(standard library only).

```python
from decimal import Decimal

from ledger import build_report, import_statement, load_rules

rules = load_rules("""
# pattern,category
salary,Income
rent,Housing
""")

text = """date,description,amount
2024-01-02,Salary January,2500.00
2024-01-03,Rent February,-950.00
"""

result = import_statement(text, rules=rules)
report = build_report(result.rows, opening_balance=Decimal("100.00"))

print(report.closing_balance)
print(report.render())
```

The complete behavioral contract is in [SPEC.md](SPEC.md).

## Development

Run the visible test suite from this directory:

```
python3 -m unittest discover -s tests -v
```
