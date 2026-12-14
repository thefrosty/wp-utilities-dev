<?php

declare(strict_types=1);

namespace TheFrosty\Fixture;

use function sprintf;

/**
 * Class Pass
 * Follows the TheFrostyCodingStandard standard; CI expects no errors.
 */
class Pass
{

    public const string GREETING = 'Hello, %s';

    protected const string FALLBACK = 'World';

    private const string SEPARATOR = ' ';

    public string $suffix = '!';

    private string $name;

    public function __construct(string $name)
    {
        $this->name = $name;
    }

    public static function create(string $name): self
    {
        return new self($name);
    }

    public function greet(): string
    {
        return sprintf(self::GREETING, $this->name()) . $this->suffix;
    }

    protected function name(): string
    {
        return $this->name !== '' ? $this->name : self::FALLBACK;
    }

    private function separator(): string
    {
        return self::SEPARATOR;
    }

    public function __toString(): string
    {
        return $this->greet() . $this->separator();
    }
}
