<?php

declare(strict_types=1);

namespace TheFrosty\Fixture;

use function sprintf;

/**
 * Class Pass
 * Follows the TheFrosty standard; CI expects no errors.
 */
class Pass
{

    public const string GREETING = 'Hello, %s';

    private string $name;

    public function __construct(string $name)
    {
        $this->name = $name;
    }

    public function greet(): string
    {
        return sprintf(self::GREETING, $this->name);
    }

    public function __toString(): string
    {
        return $this->greet();
    }
}
