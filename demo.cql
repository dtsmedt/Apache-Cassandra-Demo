-- demo.cql: resets and reloads the demo schema and data.
-- Running the script in the db through Linux:
--   docker exec -i cass1 cqlsh < demo.cql
-- Running through Powershell:
--  docker cp demo.cql cass1:/tmp/demo.cql
--  docker exec -i cass1 cqlsh -f /tmp/demo.cql

-- Start clean.
DROP KEYSPACE IF EXISTS demo;

-- RF=3 in datacenter dc1: with 3 nodes, every node holds a copy of every row.
-- 'dc1' must match CASSANDRA_DC in docker-compose.yml.
CREATE KEYSPACE demo
  WITH replication = {'class': 'NetworkTopologyStrategy', 'dc1': 3};

USE demo;

-- Query 1: "What did this user rate?"  One table, partitioned by user.
CREATE TABLE ratings_by_user (
  user_id  int,
  movie_id int,
  title    text,
  rating   int,
  PRIMARY KEY ((user_id), movie_id)
);

-- Query 2: "Who rated this movie?"  The same facts again, partitioned by movie.
-- Cassandra has no joins, so each query pattern gets its own copy of the data.
CREATE TABLE ratings_by_movie (
  movie_id int,
  user_id  int,
  title    text,
  rating   int,
  PRIMARY KEY ((movie_id), user_id)
);

-- Each rating is written to both tables in one logged batch so they stay in sync.
-- Movies: 101 The Matrix, 102 Toy Story, 103 Heat, 104 Alien, 105 Casablanca.

-- User 1
BEGIN BATCH
  INSERT INTO ratings_by_user  (user_id, movie_id, title, rating) VALUES (1, 101, 'The Matrix', 5);
  INSERT INTO ratings_by_movie (movie_id, user_id, title, rating) VALUES (101, 1, 'The Matrix', 5);
APPLY BATCH;
BEGIN BATCH
  INSERT INTO ratings_by_user  (user_id, movie_id, title, rating) VALUES (1, 102, 'Toy Story', 4);
  INSERT INTO ratings_by_movie (movie_id, user_id, title, rating) VALUES (102, 1, 'Toy Story', 4);
APPLY BATCH;
BEGIN BATCH
  INSERT INTO ratings_by_user  (user_id, movie_id, title, rating) VALUES (1, 104, 'Alien', 5);
  INSERT INTO ratings_by_movie (movie_id, user_id, title, rating) VALUES (104, 1, 'Alien', 5);
APPLY BATCH;

-- User 2
BEGIN BATCH
  INSERT INTO ratings_by_user  (user_id, movie_id, title, rating) VALUES (2, 101, 'The Matrix', 4);
  INSERT INTO ratings_by_movie (movie_id, user_id, title, rating) VALUES (101, 2, 'The Matrix', 4);
APPLY BATCH;
BEGIN BATCH
  INSERT INTO ratings_by_user  (user_id, movie_id, title, rating) VALUES (2, 103, 'Heat', 3);
  INSERT INTO ratings_by_movie (movie_id, user_id, title, rating) VALUES (103, 2, 'Heat', 3);
APPLY BATCH;
BEGIN BATCH
  INSERT INTO ratings_by_user  (user_id, movie_id, title, rating) VALUES (2, 105, 'Casablanca', 5);
  INSERT INTO ratings_by_movie (movie_id, user_id, title, rating) VALUES (105, 2, 'Casablanca', 5);
APPLY BATCH;

-- User 3
BEGIN BATCH
  INSERT INTO ratings_by_user  (user_id, movie_id, title, rating) VALUES (3, 102, 'Toy Story', 5);
  INSERT INTO ratings_by_movie (movie_id, user_id, title, rating) VALUES (102, 3, 'Toy Story', 5);
APPLY BATCH;
BEGIN BATCH
  INSERT INTO ratings_by_user  (user_id, movie_id, title, rating) VALUES (3, 103, 'Heat', 4);
  INSERT INTO ratings_by_movie (movie_id, user_id, title, rating) VALUES (103, 3, 'Heat', 4);
APPLY BATCH;
BEGIN BATCH
  INSERT INTO ratings_by_user  (user_id, movie_id, title, rating) VALUES (3, 104, 'Alien', 2);
  INSERT INTO ratings_by_movie (movie_id, user_id, title, rating) VALUES (104, 3, 'Alien', 2);
APPLY BATCH;
BEGIN BATCH
  INSERT INTO ratings_by_user  (user_id, movie_id, title, rating) VALUES (3, 105, 'Casablanca', 4);
  INSERT INTO ratings_by_movie (movie_id, user_id, title, rating) VALUES (105, 3, 'Casablanca', 4);
APPLY BATCH;

-- User 4
BEGIN BATCH
  INSERT INTO ratings_by_user  (user_id, movie_id, title, rating) VALUES (4, 101, 'The Matrix', 5);
  INSERT INTO ratings_by_movie (movie_id, user_id, title, rating) VALUES (101, 4, 'The Matrix', 5);
APPLY BATCH;
BEGIN BATCH
  INSERT INTO ratings_by_user  (user_id, movie_id, title, rating) VALUES (4, 104, 'Alien', 4);
  INSERT INTO ratings_by_movie (movie_id, user_id, title, rating) VALUES (104, 4, 'Alien', 4);
APPLY BATCH;

-- Sanity checks: user 3 has 4 ratings, and movie 101 has 3 (users 1, 2, 4).
SELECT * FROM ratings_by_user  WHERE user_id  = 3;
SELECT * FROM ratings_by_movie WHERE movie_id = 101;
