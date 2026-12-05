<?php
declare(strict_types=1);

use PHPUnit\Framework\TestCase;

require_once __DIR__ . '/../src/db.php';

final class DbTest extends TestCase
{
    public function testUsesUnixSocketWhenProvided(): void
    {
        $this->assertSame(
            'mysql:unix_socket=/cloudsql/p:r:i;dbname=appdb;charset=utf8mb4',
            buildDsn('appdb', '/cloudsql/p:r:i')
        );
    }

    public function testFallsBackToTcp(): void
    {
        $this->assertSame(
            'mysql:host=127.0.0.1;port=3306;dbname=appdb;charset=utf8mb4',
            buildDsn('appdb', null)
        );
    }
}