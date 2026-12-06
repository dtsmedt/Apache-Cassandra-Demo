# Cassandra Demo: Steps and Script

**Dataset:** movie ratings, stored twice. `ratings_by_user` answers "what did this user rate?"
and `ratings_by_movie` answers "who rated this movie?". Cassandra has no joins, so each query
pattern gets its own table.

**Screen layout:** VS Code with two split terminals open.
- Terminal A: CQL shell: `docker exec -it cass1 cqlsh`
- Terminal B: normal shell, for docker and nodetool commands

**Never stop cass1. It is the only node that exposes port 9042, and Terminal A is connected to it.**

---

## 1. Problem

- Think of Discord, Netflix or Uber: millions of writes per second, and the system can never be down.
- A single-node relational database is a bottleneck and a single point of failure for that workload.
- Cassandra's answer: many equal nodes, no leader. Data is copied to several nodes, so any node can die.
- The price: you design tables around your queries and pick how strict each read and write is.

**Comparing SQL and Cassandra:**

| | SQL (PostgreSQL) | Cassandra |
|---|---|---|
| Model | One ratings table, join to movies at query time | One table per query: `ratings_by_user`, `ratings_by_movie` |
| Scaling | Mostly vertical | Add nodes (horizontal) |
| Failure | Failover to a replica | No leader, any replica can serve |
| Consistency | Strong by default | Chosen per query |
| Ad-hoc queries | Easy | Restricted by the partition key |

## 2. Setup

Assumed: cloned repository and a terminal is already inside the `\Apache-Cassandra-Demo` directory.

Terminal B:

```bash
docker compose up -d
docker compose ps
docker exec cass1 nodetool status
```

Expected: three containers healthy, and three rows starting with `UN` in `Datacenter: dc1`. Point out:

- Three nodes, one datacenter, all `UN` (Up, Normal).
- Each node's address. The audience will see these IPs again in later steps.
- `docker-compose.yml`: one image, three services, heap capped at 512M, `cass1` is the seed.

## 3. Live Demo

Terminal A is already in `cqlsh`. Paste each block, run it, and say what it shows.

### 3a. Keyspace and tables

Terminal A:

```sql
DROP KEYSPACE IF EXISTS demo;
CREATE KEYSPACE demo WITH replication =
  {'class':'NetworkTopologyStrategy','dc1':3};
USE demo;

CREATE TABLE ratings_by_user (
  user_id int, movie_id int, title text, rating int,
  PRIMARY KEY ((user_id), movie_id)
);

CREATE TABLE ratings_by_movie (
  movie_id int, user_id int, title text, rating int,
  PRIMARY KEY ((movie_id), user_id)
);
```

Replication factor 3 means three copies of every row. The first key in `PRIMARY KEY` is the
partition key, and it decides where a row lives. In SQL this would be one table and a join.
Here the same fact is stored twice, once per question we want to ask.

### 3b. Insert and query

Terminal A:

```sql
BEGIN BATCH
  INSERT INTO ratings_by_user (user_id, movie_id, title, rating)
    VALUES (1, 101, 'The Matrix', 5);
  INSERT INTO ratings_by_movie (movie_id, user_id, title, rating)
    VALUES (101, 1, 'The Matrix', 5);
APPLY BATCH;

BEGIN BATCH
  INSERT INTO ratings_by_user (user_id, movie_id, title, rating)
    VALUES (2, 101, 'The Matrix', 4);
  INSERT INTO ratings_by_movie (movie_id, user_id, title, rating)
    VALUES (101, 2, 'The Matrix', 4);
APPLY BATCH;

BEGIN BATCH
  INSERT INTO ratings_by_user (user_id, movie_id, title, rating)
    VALUES (3, 102, 'Toy Story', 5);
  INSERT INTO ratings_by_movie (movie_id, user_id, title, rating)
    VALUES (102, 3, 'Toy Story', 5);
APPLY BATCH;

BEGIN BATCH
  INSERT INTO ratings_by_user (user_id, movie_id, title, rating)
    VALUES (3, 104, 'Alien', 2);
  INSERT INTO ratings_by_movie (movie_id, user_id, title, rating)
    VALUES (104, 3, 'Alien', 2);
APPLY BATCH;

SELECT * FROM ratings_by_user  WHERE user_id  = 3;
SELECT * FROM ratings_by_movie WHERE movie_id = 101;
```

Expected: user 3 has two rows (Toy Story 5, Alien 2), and movie 101 has two rows (users 1 and 2).

Each rating is written to both tables in one batch so the copies stay in sync. Each query names
a partition key and goes straight to the right place.

**Shortcut (to save typing):** load `demo.cql` from Terminal B to skip 3a and 3b. It resets the
keyspace and loads the full dataset, so the later steps show more rows than the "Expected"
lines below.

Linux or Mac:

```bash
docker exec -i cass1 cqlsh < demo.cql
```

PowerShell (it has no `<` redirection):

```powershell
docker cp demo.cql cass1:/tmp/demo.cql
docker exec -i cass1 cqlsh -f /tmp/demo.cql
```

### 3c. Where does the data live?

Terminal B:

```bash
docker exec cass1 nodetool getendpoints demo ratings_by_user 3
docker exec cass1 nodetool getendpoints demo ratings_by_movie 101
```

Expected: three IP addresses each, matching the three nodes in `nodetool status`.

With RF=3 on three nodes, every node holds a full copy. On a 12-node cluster each partition would
still live on three nodes, but a different three for different users and movies.

### 3d. Consistency levels and tracing

Terminal A:

```sql
CONSISTENCY QUORUM;
TRACING ON;
SELECT * FROM ratings_by_movie WHERE movie_id = 101;
TRACING OFF;
```

Expected: the rows, then a trace table. Point at the source and activity columns that show which
nodes were contacted. `QUORUM` means 2 of 3 replicas must answer. Each query chooses its own level.

### 3e. Kill one node

Terminal B:

```bash
docker stop cass3
docker exec cass1 nodetool status
```

Expected: `cass3`'s address shows `DN` (Down, Normal). **Wait for `DN` before querying.**

Terminal A:

```sql
INSERT INTO ratings_by_user (user_id, movie_id, title, rating)
  VALUES (5, 101, 'The Matrix', 5);
INSERT INTO ratings_by_movie (movie_id, user_id, title, rating)
  VALUES (101, 5, 'The Matrix', 5);
SELECT * FROM ratings_by_movie WHERE movie_id = 101;
```

Expected: both inserts succeed, and the movie now has three rows (users 1, 2 and 5). Two of three
replicas are enough for `QUORUM`, so one failure is invisible to the application.

### 3f. Kill a second node

Terminal B:

```bash
docker stop cass2
docker exec cass1 nodetool status
```

Expected: two nodes `DN`.

Terminal A:

```sql
SELECT * FROM ratings_by_movie WHERE movie_id = 101;
```

Expected: an `Unavailable` error saying it cannot achieve consistency level `QUORUM`, with 2
required and 1 alive. Cassandra refuses rather than return something it can't guarantee.

Terminal A:

```sql
CONSISTENCY ONE;
SELECT * FROM ratings_by_movie WHERE movie_id = 101;
```

Expected: the rows come back. This is the availability versus consistency trade-off, chosen per
query. With `ONE` we answer from any live replica, but it might be stale if that replica missed writes.

Start the recovery now, so it runs while the next section is presented.

Terminal B:

```bash
docker start cass2 cass3
```

## 4. What can go wrong

Keep Terminal A at `CONSISTENCY ONE` while the nodes restart.

### 4a. A query that does not fit the model

Terminal A:

```sql
SELECT * FROM ratings_by_user WHERE movie_id = 101;
```

Expected: an `InvalidRequest` error about data filtering and unpredictable performance.
`ratings_by_user` is organized by user, so asking it about a movie has no efficient path. The
answer is to ask the other table, which exists for exactly this question. But what if no table fits?

Terminal A:

```sql
SELECT * FROM ratings_by_movie WHERE rating = 5;
SELECT * FROM ratings_by_movie WHERE rating = 5 ALLOW FILTERING;
```

Expected: the first is rejected, and the second returns the five-star ratings (users 1 and 5 on
movie 101, user 3 on movie 102). `ALLOW FILTERING` works, but it scans every partition on every
node. In a real cluster it is a trap. The Cassandra answer is another table built for that query.

The cost of this design: every new query pattern means another copy of the data, and the copies
must be kept in sync. We used a batch for that. Writing the two tables with separate statements
could leave them disagreeing if one failed.

### 4b. Recovery

Terminal B:

```bash
docker exec cass1 nodetool status
```

Expected: all three `UN` again. If one is still `UJ`, it is rejoining. When a node returns, the
others replay the writes it missed (hinted handoff), and `nodetool repair` fixes anything left over.

### 4c. Common setup failures (show on a slide)

- **Docker Desktop is not running.** Running `docker compose up -d` before opening the Docker
  Desktop application fails with an error like this (Windows):

  ```
  Apache-Cassandra-Demo> docker compose up -d
  failed to connect to the docker API at
  npipe:////./pipe/dockerDesktopLinuxEngine; check if the path
  is correct and if the daemon is running: open
  //./pipe/dockerDesktopLinuxEngine: The system cannot find the
  file specified.
  ```

  Fix: open Docker Desktop, wait until it reports that the engine is running, then run the command
  again. On Mac the message is worded differently (it says it cannot connect to the Docker daemon),
  but the cause and fix are the same.
- **Exit code 137:** out of memory, so raise Docker's RAM to 6 GB.
- **Connection refused:** the node is not ready, so wait for `healthy`.
- **Port 9042 already allocated:** stop any local Cassandra.

---

## Key Takeaways

1. **Model data around queries, not entities.** One table per query, no joins. The cost is
   duplicated data that you must keep in sync (we used a batch).
2. **Replication has no leader.** With RF=3, every row has three copies and any replica can serve a request.
3. **Consistency is chosen per query.** `QUORUM` needs 2 of 3 replicas, while `ONE` accepts any
   live replica. You trade freshness against availability.
4. **The cluster survives failures.** With one node down, `QUORUM` still works. With two down,
   `QUORUM` refuses, and `ONE` still answers.
5. **The weaknesses are real.** Ad hoc queries are restricted by the partition key
   (`ALLOW FILTERING` is a trap), and extra query patterns mean extra copies of the data.

**When Cassandra fits**
- Write-heavy, always-on workloads whose queries you know in advance.
- Data that has outgrown a single machine.

**When to think twice**
- Ad hoc queries, many joins, or heavy multi-row transactions.
- Datasets that fit comfortably on one machine.