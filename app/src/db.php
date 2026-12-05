<?php
declare(strict_types=1);

/** Build the PDO DSN: Unix socket on Cloud Run (Cloud SQL connector), TCP otherwise. */
function buildDsn(string $dbName, ?string $socket, string $host = '127.0.0.1', string $port = '3306'): string
{
    return $socket
        ? "mysql:unix_socket={$socket};dbname={$dbName};charset=utf8mb4"
        : "mysql:host={$host};port={$port};dbname={$dbName};charset=utf8mb4";
}