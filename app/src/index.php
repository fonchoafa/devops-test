<?php
declare(strict_types=1);

header('Content-Type: application/json');

// Liveness endpoint: deliberately does not touch the DB, so a DB outage
// doesn't get the container killed.
$path = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH);
if ($path === '/healthz') {
    echo json_encode(['status' => 'ok']);
    exit;
}

/** Read an env var, treating empty as unset. */
function env(string $key, ?string $default = null): ?string
{
    $v = getenv($key);
    return ($v === false || $v === '') ? $default : $v;
}

$name = env('DB_NAME');
$user = env('DB_USER');
$pass = env('DB_PASSWORD');
$socket = env('DB_SOCKET'); // Cloud Run: /cloudsql/<project:region:instance>
$host = env('DB_HOST', '127.0.0.1'); // local development fallback
$port = env('DB_PORT', '3306');

if (!$name || !$user || $pass === null) {
    http_response_code(500);
    echo json_encode(['status' => 'error', 'message' => 'Database configuration missing']);
    exit;
}

// Unix socket on Cloud Run (Cloud SQL connector), TCP otherwise.
$dsn = $socket
    ? "mysql:unix_socket={$socket};dbname={$name};charset=utf8mb4"
    : "mysql:host={$host};port={$port};dbname={$name};charset=utf8mb4";

try {
    $pdo = new PDO($dsn, $user, $pass, [
        PDO::ATTR_ERRMODE            => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        PDO::ATTR_TIMEOUT            => 5,
        PDO::ATTR_EMULATE_PREPARES   => false,
    ]);
    $version = $pdo->query('SELECT VERSION() AS v')->fetch()['v'];

    echo json_encode([
        'status'    => 'ok',
        'database'  => $name,
        'mysql'     => $version,
        'transport' => $socket ? 'unix_socket' : 'tcp',
    ]);
} catch (PDOException $e) {
    // Log the real error (goes to Cloud Logging), return a generic one to the client.
    error_log('DB connection failed: ' . $e->getMessage());
    http_response_code(503);
    echo json_encode(['status' => 'error', 'message' => 'Database unavailable']);
}