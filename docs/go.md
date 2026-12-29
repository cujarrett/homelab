# Go

How Go is written here. It follows [Google's Go style guide](https://google.github.io/styleguide/go/), which is public and used at large scale.

Each rule lives in one place.

| Where | What it holds | Who checks it |
|---|---|---|
| This page | Rules that need judgement | A reviewer, or `/go-check` |
| [golangci.yml](../.github/golangci.yml) | Rules a machine can check, each with its reason | CI, and `/go-check` |

A rule moves to `golangci.yml` once a linter can check it.

# Design

## Pick the simplest tool

Reach for plain Go first, then the standard library, then a dependency. Each step up is more to learn and to patch.

Source: [Least mechanism](https://google.github.io/styleguide/go/guide#least-mechanism)

## Say "it worked" with its own result

A special value such as `""` or `-1` makes every reader learn what it means. Return `ok` or an `error` as the last result.

```go
// Before: an empty reason means the name is fine.
if reason, msg := refusedName(role); reason != "" {

// After
if reason, msg, ok := checkName(role); !ok {
```

Use an `error` when something failed, and `ok` for a plain yes or no.

Source: [In-band errors](https://google.github.io/styleguide/go/decisions#in-band-errors)

## Define an interface where it is used

The code that calls something knows which methods it needs. List only those, next to that code. A test can then swap in a small fake.

```go
// In the reconciler's package, not in the graph package.
type RoleGraph interface {
	Get(ctx context.Context, objectID string) (*graph.App, error)
	SetRoles(ctx context.Context, objectID string, roles []graph.Role) error
}
```

Write one once there are two things to put behind it, such as the real client and a fake.

Source: [Interfaces](https://google.github.io/styleguide/go/decisions#interfaces)

## Know how every goroutine ends

A goroutine is a function that runs alongside the rest. One that never ends holds its memory until the program stops. Give it a `ctx` or a channel that stops it, and wait for it before the program exits.

Source: [Goroutine lifetimes](https://google.github.io/styleguide/go/decisions#goroutine-lifetimes)

# Errors

## Say what you were doing

Add the step that failed. `%w` keeps the original error inside, so a caller can still check for it.

```go
// Before: the log says "connection refused" and nothing else.
return err

// After
return fmt.Errorf("graph request: %w", err)
```

Leave it as `return err` when the error already names the step.

Source: [Adding information to errors](https://google.github.io/styleguide/go/best-practices#error-extra-info)

## Log an error or return it

Doing both prints one failure several times. Return it, and let the caller at the top log it.

Source: [Logging errors](https://google.github.io/styleguide/go/best-practices#error-logging)

## Return errors, never panic

`panic` stops the whole program. Return an `error`, so one bad request can't take down the rest. In `main`, log the error and exit.

Source: [Don't panic](https://google.github.io/styleguide/go/decisions#dont-panic)

# Names and comments

## Don't repeat what the reader can see

The package name is always in view, so leave it out of the name. A short name suits a few lines. A name used far from where it was made needs more words.

```go
graph.GraphApp // Before
graph.App      // After
```

Source: [Repetition](https://google.github.io/styleguide/go/decisions#repetition)

## Start a doc comment with the name

Editors and `go doc` show the comment on its own. Write a full sentence that starts with the name it describes.

```go
// checkName reports whether a role may use its name.
func checkName(...)
```

Source: [Doc comments](https://google.github.io/styleguide/go/decisions#doc-comments)

# Tests

## Make a failure explain itself

Print the input, what came back and what was expected. The reader should not have to open the test.

```go
t.Errorf("FindGrant(%q) = %q, want %q", in, got, want)
```

Source: [Useful test failures](https://google.github.io/styleguide/go/decisions#useful-test-failures)

## Use a table when only the values change

Name each row, so a failure says which one broke. Cases that need their own setup or `if` get their own test.

Source: [Table-driven tests](https://google.github.io/styleguide/go/decisions#table-driven-tests)
