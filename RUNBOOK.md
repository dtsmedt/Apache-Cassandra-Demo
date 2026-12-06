# Runbook

Operational notes for running and recovering the Cassandra demo. The steps themselves
are in `DEMO_SCRIPT.md`. Setup basics are in `README.md`.

## Before presenting
- Close heavy apps. Check Docker has 6 GB (Settings > Resources).
- `docker compose up -d` and wait for `healthy`.
- `docker exec cass1 nodetool status` shows three `UN` nodes in `dc1`.
- Load the data once as a dry run: `docker exec -i cass1 cqlsh < demo.cql`.
- Open Terminal A (`docker exec -it cass1 cqlsh`) and Terminal B.
- Run `DROP KEYSPACE IF EXISTS demo;` in Terminal A so the live demo starts from nothing.

### Before each take
- [ ] Open Terminal A (`docker exec -it cass1 cqlsh`) and Terminal B (shell in the repo folder).
- [ ] Increase the terminal font size.
- [ ] Put the cluster in the **starting state** for the section being recorded (next table).
- [ ] Make sure all three nodes are `UN` unless the section starts with a node already down.

### Starting state for each recording

| Section | Starting state |
|---|---|
| 2. Setup, and 3a–3c (Dawson) | Cluster up, three `UN`. Run `DROP KEYSPACE IF EXISTS demo;` in Terminal A so the demo starts from nothing |
| 3d–3f (Tyler) | Three `UN`. `demo` keyspace holds the four ratings from 3b. Terminal A in `cqlsh` with `USE demo;` active |
| 4. What can go wrong (Will T.) | `cass2` and `cass3` just started (or still restarting), Terminal A at `CONSISTENCY ONE`, `demo` keyspace loaded, including the user 5 rating from 3e |

To get Tyler's starting state, paste the 3a and 3b blocks from `DEMO_SCRIPT.md` before recording.
Loading `demo.cql` also works, but it adds extra rows (movie 101 would have users 1, 2, 4 and then 5),
so the "three rows" in 3e and the five-star list in 4a will not match what is on screen. Say so
in the narration, or paste the blocks instead.

## Reset between runs

Fast reset (keeps the cluster running):

```bash
docker start cass2 cass3          # if the take stopped them
docker exec cass1 nodetool status # wait for three UN
```

In `cqlsh`, run `CONSISTENCY QUORUM;` to restore the default for the next take, then
`DROP KEYSPACE IF EXISTS demo;` and reload the starting state. Do not simply rerun the 3e inserts
on the same keyspace: user 5's rating already exists, so no new row would appear on screen.

Full reset (a few minutes, wipes everything):

```bash
docker compose down -v
docker compose up -d
```

## Failure scenarios

### Planned (shown in the demo)

| Scenario | What you see | Why | Fix |
|---|---|---|---|
| One node stopped, `QUORUM` | Reads and writes still work | 2 of 3 replicas up | `docker start cass3` |
| Two nodes stopped, `QUORUM` | `Unavailable` error (2 required, 1 alive) | Not enough replicas to guarantee the answer | Lower the level with `CONSISTENCY ONE`, or restart a node |
| Two nodes stopped, `ONE` | Reads work, possibly stale | Any single live replica may answer | Restart the nodes and let them catch up |
| Query a table by a column that isn't its partition key | `InvalidRequest` about data filtering | Each table is organized by its partition key (`user_id` or `movie_id`) | Query the table built for that question, or model another table. `ALLOW FILTERING` works but scans every partition |
| Node restarted | Briefly `DN` or `UJ`, then `UN` | Gossip and hint replay take time | Wait, then check `nodetool status` |

### Unplanned (not shown)

| Symptom | Likely cause | Fix |
|---|---|---|
| Container exits with code 137 | Out of memory | Raise Docker's RAM allocation, close other apps |
| `cass2` or `cass3` never starts | Previous node not healthy yet, or health check failing | `docker logs cass1`. Wait for `healthy`. If startup logs mention heap settings, remove `MAX_HEAP_SIZE` and `HEAP_NEWSIZE` together |
| `Bind for 0.0.0.0:9042 failed: port is already allocated` | Local Cassandra or another container on 9042 | Stop it, or change the mapping to `9043:9042` and use that port |
| `cqlsh` connection refused | Node still starting | Wait for `docker compose ps` to show `healthy` |
| Query returns a timeout instead of `Unavailable` right after `docker stop` | Failure detector hasn't marked the node down yet | Run `nodetool status` and wait for `DN`, then repeat the query |
| Error about an unrecognized strategy option when creating the keyspace | Datacenter isn't named `dc1` (snitch not applied) | `docker compose down -v`, check `CASSANDRA_ENDPOINT_SNITCH` and `CASSANDRA_DC`, start again |
| `docker compose up -d` says it cannot connect to the Docker API or daemon | Docker Desktop is not running | Open Docker Desktop, wait until it reports the engine is running, then rerun the command |
| PowerShell rejects `cqlsh < demo.cql` | PowerShell has no `<` input redirection | Use `docker cp` and `cqlsh -f` (see the reference table) |
| Keyspace `demo` already exists | Left over from the smoke test or a rehearsal | Run `DROP KEYSPACE IF EXISTS demo;` or load `demo.cql` |
| Node shows `UJ` for a long time | Still joining, or a bootstrap race | Wait a few minutes. If it stays, `docker compose down -v` and start again |
| Apple Silicon or ARM errors | Image platform mismatch | Check `docker logs`. The official image publishes ARM builds, so a restart or re-pull usually fixes it |

## Reference

| Task | Command |
|---|---|
| Cluster status | `docker exec cass1 nodetool status` |
| Which nodes hold a row | `docker exec cass1 nodetool getendpoints demo ratings_by_movie 101` |
| CQL shell | `docker exec -it cass1 cqlsh` |
| Load the demo data (Linux/Mac) | `docker exec -i cass1 cqlsh < demo.cql` |
| Load the demo data (PowerShell) | `docker cp demo.cql cass1:/tmp/demo.cql`, then `docker exec -i cass1 cqlsh -f /tmp/demo.cql` |
| Node logs | `docker logs cass1` |
| Stop or start a node | `docker stop cass3` / `docker start cass3` |
| Repair after an outage | `docker exec cass1 nodetool repair demo` |
| Full reset | `docker compose down -v` |