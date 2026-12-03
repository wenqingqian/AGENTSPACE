# Utils reusable tools

> Frequently used helper tools (plotting / machine state queries / run state queries / log analysis …); on-demand module: created by `scripts/optional-module.sh enable utils`.
> Principle: **reuse, do not rewrite**. Look this table up first when you need a tool, and register a new one once it is written.
> The agent maintains this index directly. The scripts themselves live under `utils/`.

## Tool inventory

<!-- example row: | plot-loss | plots the training curve | after an iteration closes | python utils/plot-loss.py data/loss.log | [utils/plot-loss.py](utils/plot-loss.py) | -->
| Tool | Purpose | When to use | Usage | Link |
| --- | --- | --- | --- | --- |
