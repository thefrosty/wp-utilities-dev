<?php

declare(strict_types=1);

namespace TheFrosty\Fixture;

/**
 * Class Fail
 * Breaks the TheFrostyCodingStandard standard on purpose; CI expects these errors.
 */
class Fail
{

    private string $name = 'World';

    public string $greeting = 'Hello';

    private function name(): string
    {
        return $this->name;
    }

    public function greet(): string
    {
        return self::GREETING . $this->greeting . $this->name();
    }

    // ClassStructure: constants belong above properties and methods.
    public const string GREETING = 'Hello';
}
