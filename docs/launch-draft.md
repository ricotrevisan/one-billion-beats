# Draft: One drum machine, two ways to update it in Phoenix

*For the maintainer to edit and post after the service is live.*

Open room 42 twice. Choose Dstar in one tab and LiveView in the other.
Put a kick on 1, 5, 9 and 13 in the first tab, press Play, then add a snare
on 5 and 13 in the second. The pattern is shared. The audio clocks are not.

Both interfaces write to the same Elixir process. Dstar posts an edit over
HTTP and applies a signal patch over SSE. LiveView handles a click on a
connected view and patches the grid from the same PubSub event. Expand
**Inspect this room** to follow your edit into the actual handlers.

The most interesting result was a mistake in the first comparison. Every
LiveView button depended on the entire room. Passing each pad its own checked
value let HEEx skip unchanged attributes. That small change reversed the
latency result: in the revised local run, LiveView reached all four clients
sooner, while Dstar had fewer application payload bytes. Those bytes omit
HTTP headers. Neither test measures when your speaker makes a sound.

- [Source](https://github.com/ricotrevisan/one-billion-beats)
- [How to repeat the comparison, including both sets of raw data](matched-benchmark.md)

If you rerun it, please include the revision, runtime versions and raw output.
What would you change about the comparison or the LiveView implementation?
