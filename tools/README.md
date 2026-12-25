# tools

Persistent permissions for neon1's short-lived tool machines. The machines, their roles, and their storage belong to neon1-harness.

| Boundary | Allows | Parameter |
|---|---|---|
| `neon1-tools-worker-boundary` | Read, write, and list `jobs/` in the job bucket | `/neon1-aws-core/tools/worker_boundary_arn` |
| `neon1-tools-stop-boundary` | End machines tagged `neon1:job=true` | `/neon1-aws-core/tools/stop_boundary_arn` |

Apply by hand, before any role attaches them:

```bash
make plan STACK=tools
```

```bash
make apply STACK=tools
```

A boundary only caps a role. The role's own policy still has to allow each action.
