#!/usr/bin/env php
<?php

declare(strict_types=1);

/**
 * Remove the development files that Composer packages left in their releases: tests, CI workflows, linter settings.
 *
 * Run it from a project's root, or better, from the project's "pre-autoload-dump" Composer script, so it runs after each
 * install and update, and the optimized autoloader doesn't list classes that are gone.
 *
 * It only looks at the top level of each production package. It never touches development packages, a package that's a
 * symlink or a Git checkout, or anything that a package's autoloader or "bin" needs.
 *
 * Usage: remove-dev-files.php [--dry-run]
 */

const CONFIG_KEY = 'remove-dev-files';

/** Names at the top level of a package, in lowercase. "*" matches anything. */
const DEVELOPMENT_FILES = [
    // Directories.
    '.changeset',
    '.circleci',
    '.claude',
    '.cursor',
    '.ddev',
    '.devcontainer',
    '.docker',
    '.github',
    '.gitlab',
    '.husky',
    '.idea',
    '.vscode',
    'test',
    'tests',
    // Git, editors and agents.
    '.editorconfig',
    '.gitattributes',
    '.gitignore',
    '.gitmodules',
    '.mailmap',
    'agents.md',
    'claude.md',
    'gemini.md',
    // For contributors.
    'code-of-conduct.md',
    'code_of_conduct.md',
    'contributing.md',
    // CI and services.
    '.codeclimate.yml',
    '.codecov.yml',
    '.coveralls.yml',
    '.gitlab-ci.yml',
    '.scrutinizer.yml',
    '.styleci.yml',
    '.travis.yml',
    '_typos.toml',
    'appveyor.yml',
    'codecov.yml',
    'renovate.json',
    'typos.toml',
    // Containers and task runners.
    '.dockerignore',
    '.wp-env.json',
    'compose.yml',
    'compose.yaml',
    'docker-compose*.yml',
    'docker-compose*.yaml',
    'dockerfile',
    'gruntfile.js',
    'gulpfile.js',
    'makefile',
    'vagrantfile',
    // PHP tools.
    '.php-cs-fixer*.php',
    '.php_cs*',
    '.phpcs.xml*',
    '.phpunit*',
    'behat.yml*',
    'captainhook.json',
    'ecs.php',
    'grumphp.yml*',
    'infection.json*',
    'phpbench.json*',
    'phpcs*.xml',
    'phpcs*.xml.dist',
    'phpmd.xml*',
    'phpstan*.neon',
    'phpstan*.neon.dist',
    'phpunit*.xml',
    'phpunit*.xml.dist',
    'psalm*.xml',
    'psalm*.xml.dist',
    'rector.php',
    // JavaScript and CSS tools.
    '.eslintignore',
    '.eslintrc*',
    '.npmrc',
    '.nvmrc',
    '.prettierignore',
    '.prettierrc*',
    '.stylelintignore',
    '.stylelintrc*',
    'eslint.config.*',
    'package-lock.json',
    'pnpm-lock.yaml',
    'stylelint.config.*',
    'yarn.lock',
];

/**
 * Stop with an error.
 */
function fail(string $message): never
{
    fwrite(STDERR, "remove-dev-files.php: $message" . PHP_EOL);
    exit(1);
}

/**
 * @return array<string, mixed>
 */
function readJson(string $file): array
{
    try {
        $data = json_decode((string)file_get_contents($file), true, 512, JSON_THROW_ON_ERROR);
    } catch (JsonException $exception) {
        fail("Couldn't read $file: {$exception->getMessage()}.");
    }

    return is_array($data) ? $data : fail("$file isn't a JSON object.");
}

/**
 * A path inside a package, without "./" and slashes around it. Empty for the package's own directory.
 */
function cleanPath(string $path): string
{
    return trim((string)preg_replace('~(^|/)(\./)+~', '$1', str_replace('\\', '/', $path) . '/'), '/');
}

/**
 * Read "keep" or "remove" from composer.json's "extra": "vendor/package" or "vendor/package/path".
 * @param array<string, mixed> $config
 * @return array<string, list<string>> The paths by package. An empty path is the whole package.
 */
function readPaths(array $config, string $key): array
{
    $paths = [];
    foreach ((array)($config[$key] ?? []) as $entry) {
        $parts = is_string($entry) ? explode('/', $entry, 3) : [];
        $path = cleanPath($parts[2] ?? '');
        if (count($parts) < 2 || in_array('', $parts, true) || in_array('..', explode('/', $path), true)) {
            fail(sprintf('%s in "extra.%s.%s" isn\'t a package or a path in one.', json_encode($entry, JSON_UNESCAPED_SLASHES), CONFIG_KEY, $key));
        }
        if ($key === 'remove' && $path === '') {
            fail(sprintf('"%s" in "extra.%s.remove" is a whole package. Name a file or directory in it.', $entry, CONFIG_KEY));
        }
        $paths[strtolower("$parts[0]/$parts[1]")][] = $path;
    }

    return $paths;
}

/**
 * The files and directories a package can't work without: what Composer autoloads, and its commands.
 * @param array<string, mixed> $package
 * @return list<string>
 */
function getNeededPaths(array $package): array
{
    $needed = (array)($package['bin'] ?? []);
    foreach (['classmap', 'files', 'psr-0', 'psr-4'] as $type) {
        $paths = (array)($package['autoload'][$type] ?? []);
        array_walk_recursive($paths, static function (mixed $path) use (&$needed): void {
            $needed[] = $path;
        });
    }

    // The package's own directory ("") doesn't say which files in it are needed.
    return array_values(array_filter(array_map(static fn(mixed $path): string => cleanPath((string)$path), $needed)));
}

/**
 * Whether one of the paths is the given path, or is inside it.
 * @param list<string> $paths
 */
function contains(string $path, array $paths): bool
{
    // Some file systems ignore case, so "Tests" can be the "tests" that a package autoloads.
    $path = strtolower($path) . '/';
    foreach ($paths as $other) {
        if (str_starts_with(strtolower($other) . '/', $path)) {
            return true;
        }
    }

    return false;
}

/**
 * Delete a file, or a directory with all that's in it. Symlinks are deleted, not followed.
 */
function delete(string $path): void
{
    if (is_dir($path) && !is_link($path)) {
        foreach (array_diff((array)scandir($path), ['.', '..']) as $name) {
            delete("$path/$name");
        }
        $deleted = rmdir($path);
    } else {
        $deleted = unlink($path);
    }

    $deleted || fail("Couldn't delete $path.");
}

$arguments = array_slice($argv, 1);
if (array_diff($arguments, ['--dry-run']) !== []) {
    fail('Usage: remove-dev-files.php [--dry-run], from the project\'s root directory.');
}
$is_dry_run = $arguments !== [];

is_file('composer.json') || fail('There\'s no composer.json here. Run it from the project\'s root directory.');
$composer = readJson('composer.json');
$config = (array)($composer['extra'][CONFIG_KEY] ?? []);
if (array_diff(array_keys($config), ['keep', 'remove']) !== []) {
    fail(sprintf('"extra.%s" can only have "keep" and "remove".', CONFIG_KEY));
}
$keep = readPaths($config, 'keep');
$remove = readPaths($config, 'remove');

$vendor = rtrim((string)(getenv('COMPOSER_VENDOR_DIR') ?: $composer['config']['vendor-dir'] ?? 'vendor'), '/');
is_file("$vendor/composer/installed.json") || fail("Composer hasn't installed anything in $vendor.");
$installed = readJson("$vendor/composer/installed.json");

$root = realpath('.') . DIRECTORY_SEPARATOR;
$count = 0;
foreach ($installed['packages'] ?? [] as $package) {
    $name = strtolower($package['name']);
    // Metapackages have no files.
    $directory = isset($package['install-path']) ? "$vendor/composer/{$package['install-path']}" : '';
    if (
        in_array($package['name'], $installed['dev-package-names'] ?? [], true) ||
        in_array('', $keep[$name] ?? [], true) ||
        !is_dir($directory)
    ) {
        continue;
    }

    // Someone's working copy, whose files can be the only ones.
    if (is_link(rtrim($directory, '/')) || file_exists("$directory/.git")) {
        continue;
    }

    // A package can't be the project, or be outside of it.
    $directory = (string)realpath($directory);
    if (!str_starts_with($directory, $root)) {
        continue;
    }

    $paths = [];
    foreach (array_diff((array)scandir($directory), ['.', '..']) as $file) {
        foreach (DEVELOPMENT_FILES as $pattern) {
            if (fnmatch($pattern, strtolower($file))) {
                $paths[] = $file;
                break;
            }
        }
    }
    $paths = array_unique([...$paths, ...$remove[$name] ?? []]);

    $needed = [...getNeededPaths($package), ...$keep[$name] ?? []];
    $removed = [];
    foreach ($paths as $path) {
        if (!file_exists("$directory/$path") && !is_link("$directory/$path")) {
            continue;
        }
        if (contains($path, $needed)) {
            in_array($path, $remove[$name] ?? [], true) &&
                fwrite(STDERR, "  {$package['name']} needs $path, so it stays." . PHP_EOL);
            continue;
        }
        // A directory in the path could be a symlink to somewhere else.
        if (!str_starts_with(realpath(dirname("$directory/$path")) . DIRECTORY_SEPARATOR, $directory . DIRECTORY_SEPARATOR)) {
            continue;
        }
        $is_dry_run || delete("$directory/$path");
        $removed[] = $path;
    }

    if ($removed !== []) {
        $count += count($removed);
        printf('  %s: %s' . PHP_EOL, $package['name'], implode(', ', $removed));
    }
}

printf(
    '%s %d development %s from the installed packages.' . PHP_EOL,
    $is_dry_run ? 'Would remove' : 'Removed',
    $count,
    $count === 1 ? 'file or directory' : 'files and directories'
);
