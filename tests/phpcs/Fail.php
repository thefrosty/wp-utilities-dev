<?php

declare(strict_types=1);

namespace TheFrosty\Fixture;

/**
 * Class Fail
 * Breaks the TheFrosty standard on purpose; CI expects these errors.
 */
class Fail
{

    public function greet(): string
    {
        return self::GREETING;
    }

    // ClassStructure: constants belong above methods.
    public const string GREETING = 'Hello';
}
