# Deprecated API mapping

The behavior column is why migrations break: read it before every swap.

| Old | New | Behavior difference to check |
|---|---|---|
| `wait(n)` | `task.wait(n)` | `wait` was throttled to about 1/30 s minimum and resumed late; `task.wait` resumes on time. Loops tuned around slow `wait` may run faster. `wait()` returned two values; `task.wait()` returns one (elapsed time) |
| `spawn(f)` | `task.defer(f)` to keep "run later" order, or `task.spawn(f)` to run now | `spawn` started after a delay; `task.spawn` runs immediately, before the next line. Code that relied on the delay (setup finishing first) must use `task.defer` |
| `delay(n, f)` | `task.delay(n, f)` | Fires closer to `n`; returns a thread you can `task.cancel` |
| `tick()` | `os.clock()` for durations; `os.time()`/`DateTime.now()` for wall time; `workspace:GetServerTimeNow()` for synced time | `tick` was local-timezone wall time: stored `tick()` values are not comparable with `os.time()` without conversion |
| `Instance.new(class, parent)` | create, set properties, set `Parent` last | Same result, fewer change events and replication; order-sensitive code (listeners on `ChildAdded`) now sees fully configured instances |
| `BodyVelocity` | `LinearVelocity` (+ `Attachment`) | Needs an attachment and `MaxForce`/`ForceLimitMode`; tune: forces and damping differ |
| `BodyPosition` / `BodyGyro` | `AlignPosition` / `AlignOrientation` | Responsiveness and force parameters differ; re-tune |
| `BodyForce` / `BodyThrust` / `BodyAngularVelocity` | `VectorForce` / `VectorForce` / `AngularVelocity` | Relative-to attachment vs world space settings |
| `part.Velocity`, `part.RotVelocity` | `AssemblyLinearVelocity`, `AssemblyAngularVelocity` | Assembly-wide, not per part |
| `workspace:FindPartOnRay(ray, ignore)` | `workspace:Raycast(origin, direction, params)` | Returns a `RaycastResult` or nil instead of (part, position); ignore lists become `RaycastParams` with `FilterType`; `Ray.Direction` length is the distance |
| `FindPartsInRegion3*`, `Region3` queries | `GetPartBoundsInBox`, `GetPartBoundsInRadius`, `GetPartsInPart` with `OverlapParams` | Box is CFrame-oriented; filtering through params; max parts setting |
| `Humanoid:LoadAnimation` | `Animator:LoadAnimation` | Load on the `Animator` under the Humanoid (create it on the server if missing) so animations replicate as expected |
| `Player:GetMouse()` | `UserInputService` / `ContextActionService`, `UserInputService:GetMouseLocation()`, camera raycasts | `Mouse.Hit` becomes an explicit raycast from the camera; touch and gamepad now need handling |
| `:connect()` / `:disconnect()` | `:Connect()` / `:Disconnect()` | None |
| `Instance:Remove()` | `Instance:Destroy()` | `Destroy` locks the instance and disconnects its events; code that re-parented a removed instance breaks (use `Parent = nil` for that) |
| `game.Workspace` | `workspace` | None |
| `unpack`, `table.getn` | `table.unpack`, `#t` | None |
| `collectgarbage("count")` | `gcinfo()` | Same value (KB); other `collectgarbage` options never worked in Roblox |
| `getfenv` / `setfenv` | Explicit module requires and parameters | Usually a design change; schedule separately |
| `PhysicsService:SetPartCollisionGroup` / `CreateCollisionGroup` | `part.CollisionGroup = name`, `PhysicsService:RegisterCollisionGroup` | Group must be registered before use |
| Legacy chat APIs | `TextChatService` | Different events and filtering; a feature rewrite, not a swap |
| `while true do wait() ... end` polling | Signals, `GetPropertyChangedSignal`, tags | Event timing differs from poll timing; re-test edge cases |

Not listed and looks old? Check the Creator Docs API reference before swapping.
