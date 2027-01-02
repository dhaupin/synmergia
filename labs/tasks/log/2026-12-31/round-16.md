# T053 correction -- where the per-request time really goes

Decomposed the ~85 ms/req (measured frame_tick=16 ms, /health=88 ms). It is
NOT the server and NOT Nagle: `curl` answers /health in ~5.7 ms. The ~80 ms
is Godot's HTTPRequest NODE driving the connection across several 16 ms
frames -- client-side, per round-trip. So:
- The batch win is real: N spawns go N x ~80 ms -> ~80 ms (measured 16.9s ->
  0.38s for 200). It removes round-trips, which is the client's cost.
- Server-side keep-alive would NOT help (server already ~5.7 ms; client frame
  cadence dominates) -- dropped from the plan.
- Kept the single-write + TCP_NODELAY in write_response (correct, helps
  non-Godot clients; does not move the Godot number).
