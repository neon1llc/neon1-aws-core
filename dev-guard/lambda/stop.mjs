// dev-guard/lambda/stop.mjs - The order a stop and a lift follow, so either can fail at any step and a lift still
// restores what was running. index.mjs supplies the AWS calls as `io`.


// The schedules that are on are saved before the first is paused. A stop run again adds to the list, never replaces it
export async function stop(state, io) {
  const on = await io.running();
  state.paused = [...new Set([...(state.paused ?? []), ...on])];
  await io.save(state);
  await io.pause(on);
  await io.deny();
  state.stopped = true;
  await io.save(state);
}

// The list is cleared only after its schedules are back on, so a lift that fails can run again
export async function lift(state, io) {
  await io.allow();
  await io.resume(state.paused ?? []);
  state.paused = [];
  state.stopped = false;
  await io.save(state);
}

// Adds the alerts just sent, and leaves the rest of the saved state alone
export const withTold = (state, due) => ({ ...state, told: [...state.told, ...due] });
