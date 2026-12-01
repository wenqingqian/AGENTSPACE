# Env — experiment environment

> This file is the **single source of truth for the experiment environment**, maintained by the agent directly.
> An environment change (new container / new conda env / new machine / dependency upgrade) is recorded here the same day.
> Test scripts belong to code repositories (versioned with the code) and are not indexed here.

## Experiment environment

| Item | Value |
| --- | --- |
| Container/image | <!-- e.g. registry.xxx/team/img:tag --> |
| conda env | <!-- e.g. py310-torch2.3 --> |
| GPU/machine | <!-- e.g. 8xA100, machine name/cluster --> |
| Key dependencies | <!-- version constraints, e.g. torch==2.3.0 --> |
| Other | <!-- env vars / mounts / network --> |
