# Adapter: JavaScript / TypeScript (`flagsmith` npm package ≥ 12.6)

Detect: `package.json` depends on `flagsmith` (browser, React Native) or `@flagsmith/flagsmith`.
The events pipeline is opt-in and marked experimental in 12.6 (`enableEvents`).

## Init (once, where the SDK is already initialised)

```js
await flagsmith.init({
  environmentID: FLAGSMITH_CLIENT_KEY,           // client-side key, already in the app's config
  api: 'https://flagsmith.example.com/api/v1/',  // self-hosted only
  enableEvents: true,
  eventProcessorConfig: { eventsApiUrl: 'https://flagsmith.example.com/api/' }, // self-hosted only: SDK appends v1/events
});
await flagsmith.identify(userId);                // experiments need an identity
```

## Exposure: where the variant is shown, not where it is read

```js
// getExperimentFlag reads the flag and records one $flag_exposure (value = variant key,
// metadata.experiment_id) only if the identity is enrolled and flags came from the server.
const flag = flagsmith.getExperimentFlag('FEATURE');
if (flag?.enabled && flag.variant === 'VARIANT') {
  renderVariant();
} else {
  renderControl();                               // control, not enrolled, or flag missing
}
```

## Conversion: where the metric event happens

```js
flagsmith.trackEvent('EVENT');                   // optional { value } for count/sum/mean metrics
```

## Cleanup after `complete`

Keep the winning branch body, delete the `if/else`, the `getExperimentFlag` call and the loser.
Keep `trackEvent` only if the event is still useful analytics. Remove `enableEvents` if nothing
else uses it.

## Pitfalls

- `feature_name` is the flag name you pass; it must equal the Flagsmith feature name exactly.
- Do not call `getExperimentFlag` in code paths that never render the variant (prefetch, SSR
  without hydration): that inflates exposures.
- React: the `useExperiment` hook does the same as `getExperimentFlag` inside components.
