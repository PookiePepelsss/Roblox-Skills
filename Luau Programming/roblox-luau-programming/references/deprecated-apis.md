# Deprecated and banned APIs

Check Creator Docs if unsure; Roblox deprecates steadily. Never emit anything in the left column.

| Avoid | Use instead |
|---|---|
| `wait(n)` | `task.wait(n)` |
| `spawn(f)` | `task.spawn(f)` (immediate) or `task.defer(f)` (end of resumption cycle) |
| `delay(n, f)` | `task.delay(n, f)` |
| `tick()` | `os.clock()` (intervals), `os.time()` / `DateTime.now()` (wall clock), `workspace:GetServerTimeNow()` (synced time) |
| `Instance.new(class, parent)` | `local x = Instance.new(class)`; set properties; set `x.Parent` last |
| `BodyVelocity`, `BodyPosition`, `BodyGyro`, `BodyForce`, `BodyThrust`, `BodyAngularVelocity` | `LinearVelocity`, `AlignPosition`, `AlignOrientation`, `VectorForce`, `AngularVelocity` |
| `part.Velocity`, `part.RotVelocity` | `AssemblyLinearVelocity`, `AssemblyAngularVelocity` |
| `workspace:FindPartOnRay*` | `workspace:Raycast(origin, direction, params)` |
| `Region3` queries | `workspace:GetPartBoundsInBox`, `GetPartBoundsInRadius`, `GetPartsInPart` |
| `Humanoid:LoadAnimation` | `Animator:LoadAnimation` (Animator under the Humanoid) |
| `Player:GetMouse()` / `PlayerMouse` | `UserInputService`, `ContextActionService`, `UserInputService:GetMouseLocation()` |
| `signal:connect(f)` (lowercase) | `signal:Connect(f)` |
| `Instance:Remove()` | `Instance:Destroy()` |
| `game.Workspace` | `workspace` or `game:GetService("Workspace")` |
| `unpack`, `table.getn` | `table.unpack`, `#t` |
| `collectgarbage("count")` | `gcinfo()` |
| `getfenv`, `setfenv`, `loadstring` | Restructure. `loadstring` is banned outright (security) |
| `PhysicsService:SetPartCollisionGroup` / `CreateCollisionGroup` | `part.CollisionGroup = "Name"` and `PhysicsService:RegisterCollisionGroup` |
| `RenderStepped` for non-camera work | `RunService:BindToRenderStep` for camera/character visuals; `Heartbeat` for the rest |
| `while true do task.wait() end` polling | Signals, `GetPropertyChangedSignal`, `CollectionService` tags |
| `DataStore:GetAsync` then `SetAsync` | `UpdateAsync` |
| `RemoteFunction:InvokeClient` | `RemoteEvent` with a reply event; never trust or wait on a client |
| Legacy Chat service APIs | `TextChatService` |

`Debris:AddItem` still works, but `task.delay(t, function() obj:Destroy() end)` or lifetime tags make cleanup explicit; prefer them in new code.

Anything marked deprecated in the Creator Docs API reference that is missing above also counts. Search before using an old-looking API.
