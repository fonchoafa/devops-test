<?php
declare(strict_types=1);

require __DIR__ . '/db.php';

header('Content-Type: application/json');

// Liveness endpoint. Not /healthz: Cloud Run's front end reserves that path.
// Deliberately skips the DB so a DB outage doesn't get the container killed.
$path = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH);
if ($path === '/health') {
    echo json_encode(['status' => 'ok']);
    exit;
}

/** Read an env var, treating empty as unset. */
function env(string $key, ?string $default = null): ?string
{
    $v = getenv($key);
    return ($v === false || $v === '') ? $default : $v;
}

$name   = env('DB_NAME');
$user   = env('DB_USER');
$pass   = env('DB_PASSWORD');
$socket = env('DB_SOCKET');

if (!$name || !$user || $pass === null) {
    http_response_code(500);
    echo json_encode(['status' => 'error', 'message' => 'Database configuration missing']);
    exit;
}

$dsn = buildDsn($name, $socket, env('DB_HOST', '127.0.0.1'), env('DB_PORT', '3306'));

try {
    $pdo = new PDO($dsn, $user, $pass, [
        PDO::ATTR_ERRMODE            => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        PDO::ATTR_TIMEOUT            => 5,
        PDO::ATTR_EMULATE_PREPARES   => false,
    ]);
    $version = $pdo->query('SELECT VERSION() AS v')->fetch()['v'];
    echo json_encode(['status' => 'ok', 'database' => $name, 'mysql' => $version,
                      'transport' => $socket ? 'unix_socket' : 'tcp']);
} catch (PDOException $e) {
    error_log('DB connection failed: ' . $e->getMessage()); // goes to Cloud Logging
    http_response_code(503);
    echo json_encode(['status' => 'error', 'message' => 'Database unavailable']);
}