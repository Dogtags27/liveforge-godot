# Adapter: Python (`flagsmith` on PyPI ≥ 6.7)

Detect: `flagsmith` in `requirements*.txt`, `pyproject.toml` or `setup.cfg`.

## Init (once, where the client is already built)

```python
from flagsmith import Flagsmith, EventProcessorConfig

flagsmith = Flagsmith(
    environment_key=os.environ["FLAGSMITH_SERVER_KEY"],   # never hard-code keys
    api_url="https://flagsmith.example.com/api/v1/",      # self-hosted only
    enable_events=True,
    event_processor_config=EventProcessorConfig(
        events_api_url="https://flagsmith.example.com/api/",  # self-hosted only: SDK appends v1/events
    ),
)
# call flagsmith.close() at shutdown, or buffered events are lost
```

## Exposure: where the variant is shown (rendered, returned to the user)

```python
# Records one $flag_exposure (value = variant key, metadata.experiment_id) only when the flag is
# enabled and the identity is enrolled in the running experiment.
flag = flagsmith.get_experiment_flag("FEATURE", identifier=user_id, traits=traits)
if flag.enabled and flag.variant == "VARIANT":
    body = render_variant()
else:
    body = render_control()
```

## Conversion

```python
flagsmith.track_event("EVENT", identifier=user_id)   # value=... for count/sum/mean metrics
```

## Cleanup after `complete`

Keep the winning branch, delete the `if/else`, the `get_experiment_flag` call and the loser.
Drop `enable_events` if nothing else tracks events.

## Pitfalls

- With local evaluation, flags resolve in-process; `get_experiment_flag` still records the
  exposure. Make sure `close()` (or the processor's flush) runs in short-lived jobs.
- Background jobs that never show anything to a user must not call `get_experiment_flag`.
