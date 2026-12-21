# The Eiwa Language Tour

Eiwa was born from a desire to write low-level systems code with the ergonomics of modern high-level languages like Kotlin. 

While Eiwa shares an almost identical baseline syntax with Kotlin, it operates in a fundamentally different environment: **there is no JVM, no massive standard library, and no runtime interpreter.** Everything is compiled directly to native code via LLVM (with a JIT for instant development loops and `-O3` optimization for production), backed by a highly optimized embedded Garbage Collector.

Because of this, some architectural decisions differ from Kotlin to provide extreme performance and absolute safety.

### Core Philosophy: Unified Type System & Explicit Declarations
- **No Primitive Types:** Eiwa has **no raw primitive types** visible to user code. Like Kotlin, every value is an instance of a `type` (`Int`, `Double`, `Bool`, `String`, `Pointer`, etc.). Built-in types are declared in `std.core` (`src/std/core.ei`) annotated with `@Primitive(...)` for backend layout mapping.
- **No Magic APIs:** Everything accessible to user code (methods, properties, operators) **must be explicitly declared in the standard library (`src/std/`)**. The compiler backend never invents "magic" floating methods without a corresponding `type`/`contract` signature in `src/std/core.ei`.

---

## 1. Module System (File-Based Namespaces)

Eiwa adopts a modern, lightweight module system inspired by ES6 and Go. Every `.ei` file is an implicit module. You don't need to define explicit `package com.x.y` declarations at the top of your files.

To use symbols from another file, you must explicitly declare exactly what you want to import using destructuring. This prevents polluting your namespace and makes dependencies crystal clear.

```kotlin
// Assumes a file named 'math.ei' exists in the same directory.
// The .ei extension is optional and will be inferred automatically.
import { add, Vector } from "math"

init {
    val v = Vector(1, 1)
    val r = add(5, 5)
}
```

**Module path resolution.** Module paths use `.` as the separator — never `/`. There are exactly three resolution rules:

| Form | Resolves against | Example |
|------|------------------|---------|
| `.x` | the **project root** (directory of the entry file) | `import { ArestBuilder } from ".arest_builder"` |
| `x` / `x.y` | the **importing file's directory** | `import { McpCall } from "mcp_call"` |
| `std.x` | the standard library package | `import { Time } from "std.time"` |

- `.mcp.mcp_builder` = `<root>/mcp/mcp_builder.ei`; `mcp.mcp_builder` = `<file_dir>/mcp/mcp_builder.ei`.
- Filesystem separators (`/`) and parent-relative prefixes (`./`, `../`, `..`) are **compile errors**. If you need a file in a parent directory, import it from the project root: `import { ArestBuilder } from ".arest_builder"`.
- The project root is the directory containing the entry file passed to `eiwa run`/`build` (or the tested directory for `eiwa test`). This keeps module paths canonical, so moving a file never silently breaks imports, and circular imports resolve to the same path instead of growing `../../..` chains.
- Inside an Eiwa package (a file under a directory tree with `eiwa.yaml`), a root-relative `.x` import also resolves against that package root and its `src/` directory. This keeps package-internal imports (e.g. `.common.ascii`, `.src.frontend.lexer`) working whether tests run inside the package or from a monorepo root.
- The `.ei` extension is optional and inferred automatically.
- **Strict Case Sensitivity:** Module paths are strictly **case-sensitive across all operating systems** (macOS, Linux, Windows). Even on case-insensitive filesystems like macOS APFS or Windows NTFS, `eiwac` actively verifies the exact casing on disk to prevent "works on Mac, breaks in CI" errors. File names and module paths should always be `snake_case` / `lowercase` (e.g. `import { Person } from ".samples.person"`).

**The Implicit Standard Library**
Eiwa comes with a core module named `system.ei` which contains fundamental types, C-bindings, and intrinsic functions (like `print`). The compiler automatically injects an `import {} from "system"` at the top of every file, making all standard functions globally available without explicitly requiring an import statement.

**Naming conventions.** File names and module paths are always `snake_case`/lowercase. Identifiers in code follow Kotlin-style casing:

| Identifier | Casing | Example |
|---|---|---|
| files, module paths | `snake_case` | `http_client.ei`, `import {...} from "std.net"` |
| functions, variables, parameters | `camelCase` | `fun pickPort()`, `val liveConn` |
| `type`, `contract`, `skill`, `object`, `enum` names | `PascalCase` | `type Button`, `contract Drawable` |
| `union` names | `PascalCase` | `union Step` |
| `enum` variants | `UPPER_SNAKE` | `Direction.NORTH` |
| C functions in `lib` blocks | `snake_case` via `@Alias` | `@Alias("curl_easy_init") fun curlEasyInit()` |

*(Note: the compiler automatically performs Name Mangling to prevent collisions across files, meaning `add` inside `math.ei` becomes `math_add` in the final native binary, ensuring absolute safety).*

---

## 2. Top-Level Statements & Side-Effects

Eiwa is designed to be highly fluid for quick scripts. The canonical entry point is `init { ... }` (consistent with `test "..." { ... }`). Bare top-level statements also run, and legacy `fun main()` still works but emits a deprecation warning.

```kotlin
// script.ei
import { add } from "math"

init {
    val a = 10
    val b = 5
    print(add(a, b))
}
```

Rules: one `init {}` per file, entry file only. `init {} + fun main()` in the same file is a `TypeError`. `task`/`await` are allowed inside `init` (with Scheduler drain), but not in bare top-level statements — wrap them in `init`.

If your code reaches the end of the file, it exits successfully (returning `0` to the OS). If you want to force an exit with an error code, you can use the built-in `exit(code)` function natively. CLI args come from `Process.args()`.

**The Golden Rule of Modules (No Side-Effects):**
Top-level execution is **only allowed in your root file** (the one you pass to `eiwa run`). If an *imported* file tries to run top-level statements (like calling `print`), the compiler will strictly block it and throw an `ImportSideEffectsNotAllowed` error. 

Imported files must be "passive libraries", meaning they should only **declare** things (Functions, Types, Tests, etc.). This ensures maximum code hygiene and predictable execution paths.

---

## 3. Arrays and Loops

Eiwa features a native type system for dynamic arrays and full-featured generic **collections**, along with ergonomic `for` and `while` loops.

> **No `continue`:** Eiwa has no `continue` statement. `leave` always exits the loop entirely — to skip the rest of an iteration, guard it with `if`/`else`.

### 3.1 Collections and `for` Loops

The `[Type]` syntax is syntactic sugar for an immutable **`List<T>`**. Read elements with `[index]` or `.get(index)`, and check size with `.size()`. For mutation, call `.mut()` on any collection to get a `MutableList<T>` (see [Section 7.5](#75-mutability-conversion----mut-and-freeze)).

Eiwa uses an ergonomic **lambda-style `for` block** to iterate over `List<T>`, `MutableList<T>`, native arrays — and, since Phase 75, over `Map<K, V>` / `MutableMap<K, V>` (see [Section 7.2](#72-map--mutablemap) for map iteration and `keys()`/`values()` views):
- **Implicit parameter (`it`)**: When no parameter is specified, `it` is injected into the loop scope.
- **Explicit parameter (`name ->`)**: Define a custom parameter name.
- **Explicit typed parameter (`name: Type ->`)**: Optionally add type annotations.
- **Reverse iteration (`asReversed()`):** `List<T>` and `MutableList<T>` expose `.asReversed()`, a lazy zero-copy live view; `for (numbers.asReversed()) { ... }` walks from the last element to the first (see [Section 7.1](#71-list--mutablelist)).

```kotlin
init {
    val numbers = [1, 2, 3, 4, 5]
    
    // Implicit 'it' parameter
    var sum = 0
    for (numbers) {
        sum = sum + it
    }
    assert(sum == 15)
    
    // Explicit named parameter
    var product = 1
    for (numbers) { n ->
        product = product * n
    }
    assert(product == 120)

    // With explicit 0-based index and element parameter
    var formatted = ""
    for (numbers) { idx, n ->
        formatted = formatted + idx.toString() + ":" + n.toString() + " "
    }
    assert(formatted == "0:1 1:2 2:3 3:4 4:5 ")

    // Reverse iteration without copying (logical index 0 is the last element)
    var reversed = ""
    for (numbers.asReversed()) { idx, n ->
        reversed = reversed + idx.toString() + ":" + n.toString() + " "
    }
    assert(reversed == "0:5 1:4 2:3 3:2 4:1 ")
}
```

### 3.2 `while` Loops

Classic condition-based loops are fully supported:

```kotlin
init {
    var i = 0
    while (i < 5) {
        i = i + 1
    }
    assert(i == 5)
}
```

`leave` exits the innermost `while`/`for` loop early (no `continue` in Eiwa — skipping an iteration is written with `if`/`else`):

```kotlin
init {
    var i = 0
    var total = 0
    while (true) {
        if (i >= 5) {
            leave
        }
        if (i != 0) {
            total = total + i
        }
        i = i + 1
    }
    assert(total == 10)
}
```

### 3.3 `for` as an Expression (map-style)

When a `for` loop appears where a value is used (variable initializer, assignment right-hand side, `return`, or the trailing position of a value block), it collects each iteration's trailing expression into a `List<T>` — like Kotlin's `list.map {}`:

```kotlin
val doubled = for ([1, 2, 3]) { it * 2 }
assert(doubled.size() == 3)
assert(doubled[0] == 2)
assert(doubled[2] == 6)

// `leave` ends early with what was collected so far;
// `leave v` appends `v` and ends
val first2 = for ([1, 2, 3, 4]) { i, n ->
    if (i == 2) {
        leave
    }
    n * 10
}
assert(first2.size() == 2)
assert(first2[1] == 20)

// Iterations yielding `null` are skipped (inline filter)
val odds = for ([1, 2, 3, 4]) { n ->
    if (mod(n, 2) == 1) n
}
assert(odds.size() == 2)
assert(odds[0] == 1)
assert(odds[1] == 3)
```

Correspondence with Kotlin (`for` is Eiwa's `map` + `filter` — no separate functions needed):

| Kotlin | Eiwa |
|---|---|
| `xs.map { it * 2 }` | `for (xs) { it * 2 }` |
| `xs.filter { c(it) }` | `for (xs) { if (c(it)) it }` |
| `xs.filter { c(it) }.map { f(it) }` | `for (xs) { v -> if (c(v)) f(v) }` |

```kotlin
// map + filter in a single pass
val big = for ([1, 2, 3, 4, 5]) { n ->
    if (n * 10 > 20) n * 10 else null
}
assert(big.size() == 3)
assert(big[0] == 30)
assert(big[2] == 50)
```

Rules: the loop always yields `List<T>`; a `Void` body in value position is a compile-time error; `for`-as-value over `Map` and inside `task {}` is rejected (sync `List` iteration only, for now). Used as a statement, `for` behaves exactly as before with zero allocation.

### 3.4 Loop Utility Functions (`repeat`, `loop`, `retry`)

Eiwa's standard library (`std.system`, implicitly imported into every program) provides higher-order loop helpers:

#### `repeat(count) { ... }`
Executes a block `count` times, passing the 0-indexed iteration count as `it` (or a named parameter):

```kotlin
init {
    // Passes 0, 1, 2 as 'it'
    repeat(3) {
        println("Iteration: " + it.toString())
    }

    // Explicit parameter name
    repeat(4) { step ->
        println("Step " + step.toString())
    }
}
```

#### `loop { ... }`
Executes an infinite loop (convenient wrapper for continuous worker loops and server tasks):

```kotlin
init {
    loop {
        println("Processing continuously...")
    }
}
```

#### `retry(times) { ... }`
Executes a block up to `times` attempts, catching any `Throwable` exceptions before retrying:

```kotlin
init {
    retry(3) { attempt ->
        println("Attempt: " + attempt.toString())
        connectService()
    }
}
```

#### `every(intervalMs[, limit]) { ... }`
Interval ticker: runs the block immediately, then every `intervalMs`
milliseconds. Without `limit` it ticks forever; `leave` stops it early:

```kotlin
every(1000) { i ->
    println("tick " + i.toString())
    if (i >= 4) {
        leave // stops after 5 ticks
    }
}

every(100, 3) { i ->
    println("bounded tick " + i.toString())
}
```

Like `repeat`/`loop`, `every` is an `@Embed` loop driver: `leave v`
delivers the call value, and the waits block the thread outside `task {}`
but suspend cooperatively inside a task body.

#### `leave` inside `repeat` / `loop` / `retry` (break, not skip)

A bare `leave` targeting one of these blocks **ends the whole loop**
(like `leave` in `for`/`while`), it does not skip to the next iteration:

```kotlin
repeat(10) { i ->
    if (i == 3) {
        leave // stops repeat entirely (runs 0, 1, 2)
    }
}

loop {
    if (done()) {
        leave // exits the infinite loop
    }
}

retry(5) { attempt ->
    if (giveUp()) {
        leave // finishes the attempt (past failures are discarded)
    }
}
```

Mechanics: `repeat`/`loop` are `@Embed` — the body is pasted at the call
site, so `leave` binds textually to the pasted loop (Kotlin-style).
Region exit rides the `ControlFlow` contract (not `Throwable`), so generic
handlers never observe it — bare `catch {}`, `catch (e: Throwable)` and
bare `try {}` let it through; only an explicit `catch (e: ControlFlow)`
intercepts it. `return` inside these blocks is non-local (it returns from
the enclosing function, with a value if one is given), and `leave`
inside a nested `for`/`while`/lambda still targets the innermost construct.

#### Custom loop drivers via `@Embed`

Your own loop drivers get the same semantics by marking the function
`@Embed` and invoking the block directly — no annotations, no wrappers:

```kotlin
@Embed
fun myEach(n: Int, block: (Int) -> Void) {
    var i = 0
    while (i < n) {
        block(i)
        i = i + 1
    }
}
```

Any other higher-order function keeps plain lambda semantics (`leave`
just exits the block).

#### `repeat` / `loop` as expressions (`leave v`)

`repeat` and `loop` also yield a value: `leave v` delivers `v` as the call's
result (`T?`, `null` when the loop completes without `leave`):

```kotlin
val found = repeat(files.size) { i ->
    if (files[i].endsWith(".ei")) {
        leave files[i]
    }
}
// found: String? — null when no .ei file exists

val answer = loop {
    leave 42
}
```

Mixed `leave` value types are a `TypeError`, and `leave v` outside these
drivers (plain higher-order functions, `retry`, detached closures) is
rejected — only `repeat`/`loop` (and custom `@Embed` drivers, below) deliver.

#### `@Embed`: inlining + non-local `return`

Marking a free function `@Embed` pastes its body at each call site
(Kotlin-`inline` style, no runtime closure). Pasted blocks see the
caller's scope: `return` inside one returns from the caller (non-local
return), and `leave` binds to the innermost enclosing loop including
caller loops.

Rules: free functions only (methods/extensions are rejected); block
parameters must be invoked directly as `block(...)` — forwarding one as a
value is a `TypeError`; a recursive `@Embed` call cannot be inlined.
Inlining is textual, so suspension points (`sleep`/`yield`) and `task`
bodies compose naturally. Each expansion duplicates the body (same
code-bloat trade-off as Kotlin `inline`).

---

## 4. String Escape Sequences

Eiwa supports Kotlin-style backslash escape sequences inside double-quoted string literals. The following escape sequences are recognized and processed by the compiler:

* `\"` – Double quote
* `\\` – Backslash
* `\n` – Newline
* `\r` – Carriage return
* `\t` – Tab
* `\b` – Backspace
* `\'` – Single quote
* `\$` – Escaped dollar sign (outputs a literal `$`, prevents template interpolation)

```kotlin
init {
    val escapedQuote = "He said \"Hi\""
    val backslash = "C:\\eiwa\\bin"
    val multiline = "First Line\nSecond Line"
    val priceLiteral = "Price is \$100 USD"
    
    assert(escapedQuote.length == 12) // counts exact characters (excluding the backslash escape character)
    assert(priceLiteral == "Price is $100 USD")
}
```

The compiler's Type Checker automatically calculates the correct length of string literals in bytes after resolving these escape sequences, ensuring complete compatibility with standard library functions and C runtime operations.

A literal line break inside `"..."` is preserved as-is (multiline strings need no triple-quote delimiter, and indentation is kept literally):
```kotlin
val s = "one
two"
assert(s == "one\ntwo")
```

Dedent is opt-in via `trimIndent()` / `trimMargin()` (Kotlin-style, from `std.string`):
```kotlin
val indented = "
    hello
      world
    "
assert(indented.trimIndent() == "hello\n  world")

val margined = "
    |hello
    |  world
    "
assert(margined.trimMargin() == "hello\n  world")

val hashed = "
    #hello
    #  world
    "
assert(hashed.trimMargin("#") == "hello\n  world")
```

### 4.1 String Concatenation (`+`)

Strings can be directly concatenated with other `String`s, any primitive type (`Int`, `Double`, `Bool`), or any custom `type`/`object` implementing the `Stringable` contract:

```kotlin
type User(val id: Int, val name: String) : Stringable {
    implement fun toString(): String = "User(id=" + id + ", name=" + name + ")"
}

init {
    val count: Int = 10
    val price: Double = 19.99
    val inStock: Bool = true
    val user = User(1, "Alice")

    // Automatic string coercion via Stringable
    val label = "Items: " + count
    val msg = "Total: $" + price + " (Available: " + inStock + ")"
    val info = "Customer: " + user
    
    assert(label == "Items: 10")
    assert(msg == "Total: $19.99 (Available: true)")
    assert(info == "Customer: User(id=1, name=Alice)")
}
```

### 4.2 String Templates & Interpolation (`$var`, `${expr}`)

Eiwa supports native Kotlin-style string templates. Expressions and variables can be directly embedded into double-quoted string literals:

* **Simple Identifiers:** `$variableName`
* **Arbitrary Expressions:** `${expression}` (including arithmetic, property reads, method calls, or nested logic)
* **Escaped Dollar Sign:** `\$` emits a literal `$` without triggering interpolation. `$` followed by a digit is always literal (e.g. SQL `"WHERE id = $1"` needs no escape).

```kotlin
type Account(val id: Int, val holder: String, val balance: Double) : Stringable {
    implement fun toString(): String = "Account(id=$id, holder=$holder, balance=\$$balance)"
}

init {
    val name = "Eiwa"
    val version = 1
    val greeting = "Welcome to $name v$version!"
    assert(greeting == "Welcome to Eiwa v1!")

    // Arithmetic & expressions
    val a = 10
    val b = 25
    val calc = "Sum of $a + $b is ${a + b}, doubled is ${(a + b) * 2}"
    assert(calc == "Sum of 10 + 25 is 35, doubled is 70")

    // Properties and methods
    val lang = "compiler"
    val stats = "The word '$lang' has ${lang.length} letters"
    assert(stats == "The word 'compiler' has 8 letters")

    // Custom Stringable objects
    val acc = Account(42, "Alice", 1500.5)
    val statement = "Customer status: $acc"
    assert(statement == "Customer status: Account(id=42, holder=Alice, balance=\$1500.5)")

    // Escaped dollar signs for monetary representations
    val cost = 99
    val receipt = "Total price: \$$cost"
    assert(receipt == "Total price: \$99")
}
```

> **High-Performance Single-Buffer Allocator:** Unlike chained `+` concatenation which creates intermediate heap allocations for each operator, Eiwa's LLVM backend computes the cumulative length of all template segments and allocates **a single contiguous memory buffer** in Boehm GC (`gcMalloc`), copying all fragments sequentially via SIMD `memcpy` in linear $O(L)$ time with zero GC heap fragmentation.

---

## 5. Union Types & Compile-Time Null Safety

Eiwa provides first-class support for **Union Types** (`Type1 | Type2`). Union types allow a variable, parameter, or generic collection to hold values of multiple distinct types statically.

### 5.1 General Union Types (`T1 | T2`)

You can declare variables and generic containers with union types:

```kotlin
// Variable holding either a String or an Int
var payload: String | Int = "Eiwa"
assert(payload == "Eiwa")

// Re-assigning to another valid variant type of the union
payload = 42
assert(payload == 42)
```

**Multi-Type Maps (`Map<K, V1 | V2>`)**
Union types integrate natively with generic collections like `Map` and `MutableMap`:

```kotlin
import { MutableMap } from "std.collections"

init {
    // Map with values that can be String or Int
    val map: MutableMap<String, String | Int> = MutableMap()
    map["name"] = "Eiwa"
    map["version"] = 1
    
    assert(map["name"] == "Eiwa")
    assert(map["version"] == 1)
}
```

> **Closed sums:** open unions like `String | Int` accept any listed type
> structurally. When the variants carry payloads and the set must be closed
> (compiler-checked exhaustiveness + serialization dispatch), use `union`
> (§11.10) — or an inline anonymous union (§11.11) for one-off sets.

### 5.2 Compile-Time Null Safety (`T | Null`)

Null Pointer Exceptions (NPEs) are the bane of native systems programming, often resulting in fatal `Segmentation Faults` in C/C++. Eiwa prevents this statically by modeling nullability as a Union Type (`T | Null` or `T?`).

In Eiwa, `null` is not a primitive value that can be assigned anywhere. It is a strictly enforced **Union Type**.

```kotlin
// 'admin' is strictly a User. It CANNOT be null.
val admin: User = User("Leo")

// 'guest' is a Union Type: (User | Null)
val guest: User? = null
val guest: User | Null // equally valid syntax 
```

If you try to access `guest.name`, the Eiwa compiler will **block the compilation**, because you are trying to access a property on something that might be `null`.

**Safe Calls:**
```kotlin
// The Elvis Operator (?:) unwraps the Union Type safely.
val finalName = guest?.name ?: "Unknown"

// The Bang-Bang Operator (!!) forces unwrap, trusting the developer.
// Use with caution!
val dangerousName = guest!!.name
```

**Smartcast (null check narrows `T?` to `T`):**
After an explicit null check, a `val` of nullable type narrows to its
non-null variant — no `?.` / `!!` needed. Works in `if`, in the ternary,
and in `when` with a `null` branch:
```kotlin
fun len(s: String?): Int {
    if (s != null) {
        return s.length   // s: String here
    }
    return -1
}

fun early(s: String?): Int {
    if (s == null) {
        return -1         // diverging branch...
    }
    return s.length       // ...so s: String below
}

val n: Int = if (s != null) s.length else -1
val m: Int = (s != null) ? s.length : -1
val k = when (s) {
    null -> -1
    else -> s.length      // narrowed (a `null` branch exists)
}
```
Rules (v1): only immutable `val`s narrow (params, locals, `val` fields —
a mutated `var` keeps requiring `?.`/`!!`); reference types only
(`Int?`/`Bool?`/`Double?` still need `?.`/`!!`); `while` conditions do not
narrow. `&&` / `||` chains narrow too: the right side of `&&` sees the
`!= null` facts from the left (`if (s != null && s.length > 0)`), the right
side of `||` sees the `== null`-negated facts, the `then` branch pins every
`!= null` conjunct and the `else` branch every `== null` disjunct. Early exit
is `return` / `throw` / `leave`, so `if (id == null || done) { return ... }`
leaves `id` narrowed below. Member chains never narrow — bind first
(`val v = this.values.get(k)`). A `?.`/`!!` applied after the narrowing is
a no-op and produces a `warning` (the build still passes).

`Pointer` is non-nullable like any other `T`; use `Pointer?` (or `Pointer | Null`)
for C handles that can be `NULL`. Comparing a non-nullable value with `null` using
`== null` is a compile error; `!= null` on a non-nullable type compiles with a
`warning` that the check is redundant.

**Nullable FFI returns (`Pointer?`):**
Declare C functions that can return `NULL` with `Pointer?`:

```kotlin
@Header("<stdio.h>")
lib NativeFiles {
    fun fopen(path: String, mode: String): Pointer?
}
```

The checker rejects passing a `Pointer?` result to a `Pointer` parameter
(or returning it where `Pointer` is expected) until it is narrowed with
`if (p != null)`, an early `return`/`throw`, `?:`, or `!!`. Raw `Pointer`
values still satisfy `Pointer` parameters; mark nullable C results as
`Pointer?` at the FFI boundary so callers must check them.

---

## 6. Exception Handling (try-catch)

Eiwa features a native structured exception handling system using `try` and `catch` blocks. There is no exception hierarchy: any type that implements the built-in `Throwable` contract can be thrown:

```kotlin
type InvalidAgeException(val text: String) : Throwable {
    implement fun message(): String {
        return this.text
    }
}

fun checkAge(age: Int) {
    if (age < 18) {
        throw InvalidAgeException("Invalid age: " + age.toString())
    }
}
```

Exceptions propagate up function call frames until they encounter a matching handler.

`throw` also works as the value of `return` and `leave` — it diverges
(`Nothing`), so it fits any expected type without breaking the reading flow:
```kotlin
fun fetchName(required: Bool): String {
    if (required) {
        return "guest"
    }
    return throw InvalidAgeException("name is required")
}

val f: (Int) -> Int = { x ->
    if (x < 0) {
        leave throw InvalidAgeException("negative: " + x.toString())
    }
    x * 2
}
```
`throw` anywhere else (variable initializer, call argument, operand) is still
rejected — only the `return`/`leave` value slots accept it.

### 6.1 Basic Usage
Eiwa supports two forms of `try`. The standard form catches specific exception types:
```kotlin
try {
    checkAge(15)
} catch (e: InvalidAgeException) {
    print("Error caught: " + e.message())
}
```

You can also write a bare `try` block **without any `catch` clause**. This is unique to Eiwa: any exception thrown inside is silently swallowed, making it ideal for optional or best-effort operations:
```kotlin
try {
    checkAge(15) // Exception is caught and ignored
}
```

### 6.2 Multi-Catch
You can catch multiple exceptions in a single block using the union syntax `|`. In this case, the caught exception `e` is statically typed as the `Throwable` contract (with dynamic dispatch):
```kotlin
try {
    checkAge(15)
} catch (e: InvalidAgeException | ConnectionException) {
    print("Exception caught: " + e.message())
}
```

You can also catch directly by the `Throwable` contract to handle any throwable value:
```kotlin
try {
    checkAge(15)
} catch (e: Throwable) {
    print("Exception caught: " + e.message())
}
```

### 6.3 Catch-All
If you omit the variable declaration in a `catch` block, it acts as a **catch-all** that intercepts any exception:
```kotlin
try {
    checkAge(15)
} catch {
    print("A generic error occurred.")
}
```

### 6.4 `try` as an Expression (`T?`, `runCatching {}.getOrNull()`)
A bare `try` without `catch` can be used where a value is expected (variable
initializer, assignment right-hand side, `return`, trailing of a value block).
On success it yields the trailing expression of the block; on exception it
yields `null` — the native substitute for Kotlin's
`runCatching { f() }.getOrNull()`, with no `Result` wrapper:
```kotlin
val result: String? = try { PersonaGoal.fetch() }
// ok -> value | throw -> null

// composes with `?:` (the elvis LHS counts as a value slot)
val greeting: String = try { fetchName() } ?: "guest"
```
Rules: the type is `T?` (`T??` flattens, like the short ternary); a `Void`
body in value position is a compile-time error; `try` with `catch` in value
position and `try`-as-value inside `task {}` are rejected (synchronous code
only, for now). As a statement, `try` stays `Void` with zero behavior change.

### 6.5 Resource Management with `use`
The stdlib `use(receiver) { ... }` helper runs a block and closes the
receiver afterwards — the native substitute for try-with-resources. If
the receiver implements the `Closeable` contract (`fun close()`), it
is closed on both the success path and when the block throws (the
original exception is rethrown after closing):
```kotlin
use(openFile("data.txt")) { file ->
    print(file.read())
}
// closed here, even on exception
```
Any type with a `close()` method can implement `Closeable` to take
part; receivers without it simply run the block with no cleanup.

---

## 7. Collections (List, Map, Set)

Eiwa comes with a rich, generic standard library of collection types in `std.collections`. Collections fall into two categories: **immutable** (safe, read-only snapshots) and **mutable** (full read-write).

Import what you need:

```kotlin
import { List, MutableList, Map, MutableMap, Set, MutableSet } from "std.collections"
```

---

### 7.1 List & MutableList

`List<T>` is a **read-only** ordered sequence. Create one with a bracket literal — the same syntax as a native array:

```kotlin
val nums: List<Int> = [10, 20, 30]

// Index access with brackets
val first = nums[0]       // 10

// Size
val n = nums.size()       // 3

// Read by position
val second = nums.get(1)  // 20
```

`MutableList<T>` wraps a `List<T>` and allows mutation:

```kotlin
val items: List<Int> = [5]
val list: MutableList<Int> = MutableList(items)

list.add(10)
list.add(20)
list.set(0, 99)   // overwrite position 0
list.remove(1)    // remove by index

assert(list.size() == 2)
assert(list.get(0) == 99)
```

You can also get a `MutableList` from any existing `List` by calling `.mut()`, and convert back to an immutable `List` via `.freeze()` (see [Section 7.5](#75-mutability-conversion----mut-and-freeze)):

```kotlin
val frozen: List<Int> = [1, 2, 3]
val mutable = frozen.mut()   // MutableList<Int>
mutable.add(4)
val back = mutable.freeze()  // List<Int> again
```

**Type inference** works out-of-the-box. The compiler resolves the element type from the literal:

```kotlin
val list = MutableList([42])  // inferred: MutableList<Int>
list.add(100)
```

#### Reverse View — `asReversed()`

`List<T>` and `MutableList<T>` provide `asReversed(): ReversedList<T>`, a **lazy, zero-copy live view** over the same backing storage. `ReversedList<T>` exposes `size()`, `get(index)` / `[index]` (mapping index `i` to `size - 1 - i`), `isEmpty()`, `isNotEmpty()` and `toString()`; no elements are copied. Mutations to the underlying `MutableList` are visible through its reversed view.

`for` accepts a `ReversedList<T>` directly and iterates from the end to the start; the optional index is logical (`0` is the original last element), and `leave`/`return`, nested loops and value-collecting `for` behave normally. The compiler lowers the loop to a reverse index over the backing list — it does not copy the list or allocate a reversed array.

```kotlin
val numbers = [1, 2, 3]
val rev = numbers.asReversed()
assert(rev.size() == 3)
assert(rev.get(0) == 3)
assert(rev[1] == 2)
assert(rev.toString() == "[3, 2, 1]")

var out = ""
for (rev) { i, n ->
    out = out + i.toString() + ":" + n.toString() + " "
}
assert(out == "0:3 1:2 2:1 ")

val doubled = for (rev) { n -> n * 2 }
assert(doubled.toString() == "[6, 4, 2]")

val mutable = MutableList<Int>()
mutable.add(1)
mutable.add(2)
val live = mutable.asReversed()
mutable.add(3)
assert(live.size() == 3)
assert(live[0] == 3)
```

---

### 7.2 Map & MutableMap

Maps are associative containers. The cleanest way to create one is with the **`of` infix literal syntax** inside brackets:

```kotlin
// Immutable literal map (Map<String, String>)
val capitals = [
    "Brazil" of "Brasília",
    "France" of "Paris",
    "Japan"  of "Tokyo"
]

// Read by key using brackets (returns the value or null)
val capital = capitals["Brazil"]  // "Brasília"
val missing  = capitals["India"]  // null
```

The `of` keyword is a reserved **infix pair constructor**. Each `key of value` expression creates one entry. The compiler deduces `K` and `V` from the first pair.

`Map<K, V>` (immutable) exposes only `.get(key)` and `.contains(key)`.

`MutableMap<K, V>` adds writes via `put` — or the bracket sugar `map[key] = value` (which desugars to `put`):

```kotlin
val m = MutableMap<String, Int>()
m.put("a", 1)
m["b"] = 2          // same as m.put("b", 2)
m["a"] = 41         // update

assert(m["a"] == 41)
assert(m.size() == 2)
```

#### Iterating over maps with `for`

`for` over a map yields each entry as a `Node<K, V>` (access `.key` / `.value`). Like lists, the first slot stays the **0-based enumeration index** — there is no `(k, v)` destructuring form, since it would collide with `(index, item)`:

```kotlin
val capitals = [
    "Brazil" of "Brasília",
    "France" of "Paris"
]

// Transparent 'it' (no arrow): it is the Node
for (capitals) {
    println(it.key + " -> " + it.value)
}

// Explicit entry name
for (capitals) { entry ->
    println(entry.key + " -> " + entry.value)
}

// Index + entry
for (capitals) { i, entry ->
    println(i.toString() + ": " + entry.key)
}
```

#### `keys()` / `values()` views

`map.keys()` and `map.values()` return **lazy, zero-allocation views** over the same buckets (no copy — a live view). Iterating a view walks the table directly; `size()` counts by walking:

```kotlin
for (capitals.keys()) { k ->
    println(k)   // "Brazil", "France" (visitation order)
}

for (capitals.values()) { i, v ->
    println(i.toString() + ": " + v)
}

assert(capitals.keys().size() == 2)
assert(capitals.values().isNotEmpty() == true)
```

---

### 7.3 Set & MutableSet

A `Set<T>` is an unordered collection of **unique** values backed by a `Map<T, Bool>`.

```kotlin
val tags = MutableSet(items)   // inferred: MutableSet<String>

tags.add("Eiwa")
tags.add("Zig")
tags.add("Eiwa")  // duplicate is silently ignored

assert(tags.contains("Eiwa") == true)
assert(tags.contains("Rust")   == false)
```

`Set<T>` (immutable) wraps a `Map<T, Bool>` and only exposes `.contains(element)`.

---

### 7.4 Literal Sugar Reference

| Syntax | Meaning |
|---|---|
| `[1, 2, 3]` | `List<Int>` literal |
| `["a", "b"]` | `List<String>` literal |
| `["k" of "v", ...]` | `Map<String, String>` literal (immutable) |
| `map["key"]` | read from `Map` or `MutableMap` |
| `map["key"] = val` | write to `MutableMap` |

> **Note:** The bracket literal `[x of y, ...]` always produces an **immutable** `Map`. For a mutable map you must use `MutableMap(...)` explicitly.

---

### 7.5 Mutability Conversion — `.mut()` and `.freeze()`

Eiwa collections are **immutable by default**. When you need to mutate a snapshot, call `.mut()` to get a mutable view. When you're done mutating and want to hand off a safe read-only handle, call `.freeze()`.

| Method | From | To | Description |
|---|---|---|---|
| `.mut()` | `List<T>` | `MutableList<T>` | Wraps the list for mutation |
| `.mut()` | `Map<K,V>` | `MutableMap<K,V>` | Wraps the map for mutation |
| `.mut()` | `Set<T>` | `MutableSet<T>` | Wraps the set for mutation |
| `.freeze()` | `MutableList<T>` | `List<T>` | Returns the immutable backing list |
| `.freeze()` | `MutableMap<K,V>` | `Map<K,V>` | Returns the immutable backing list |
| `.freeze()` | `MutableSet<T>` | `Set<T>` | Returns the immutable backing map |

**Pattern: build then freeze**

```kotlin
import { List } from "std.collections"

init {
    // Start with an immutable snapshot
    val base: List<Int> = [10, 20]

    // Upgrade to mutable, mutate freely
    val builder = base.mut()
    builder.add(30)
    builder.set(0, 99)

    // Downgrade back to safe, immutable view
    val result = builder.freeze()
    assert(result.size() == 3)
    assert(result[0] == 99)
    assert(result[2] == 30)
}
```

**Pattern: collect into a mutable map, then share immutably**

```kotlin
import { Map } from "std.collections"

init {
    val seed: Map<String, Int> = ["a" of 1]

    val m = seed.mut()
    m["b"] = 2
    m["c"] = 3

    val snapshot = m.freeze()  // safe to pass around
    assert(snapshot["b"] == 2)
}
```

> **Design note:** `.mut()` does not copy the underlying data — the mutable wrapper operates directly on the same internal storage. `.freeze()` returns a reference to that same storage as an immutable handle. This means both operations are **O(1)** regardless of collection size.

---

### 7.6 Concatenating Lists — `add`, `addAll` and `+`

`MutableList<T>` accepts a whole list where Kotlin uses `addAll`, via an overload of `add`. Both `List<T>` and `MutableList<T>` also support the `+` sugar, which always returns a **new** immutable `List<T>` (the operands are never mutated):

```kotlin
import { List, MutableList } from "std.collections"

init {
    // In-place append of another list (Kotlin: addAll)
    val allPosts = [1, 2].mut()
    val posts: List<Int> = [3, 4]
    allPosts.add(posts)      // overload: add(elements: List<T>)
    allPosts.addAll([5, 6])  // alias with the Kotlin name

    assert(allPosts.size() == 6)
    assert(allPosts.get(5) == 6)

    // Sugar: list + list and list + element return a NEW List
    val a: List<Int> = [1, 2]
    val b: List<Int> = [3, 4]
    val c = a + b            // [1, 2, 3, 4]
    val d = a + 99           // [1, 2, 99]

    assert(c.size() == 4)
    assert(a.size() == 2)    // operands are unchanged

    // Works on MutableList receivers too (still returns List)
    val m = [10, 20].mut()
    val combined = m + b     // [10, 20, 3, 4]
    assert(combined.size() == 4)
}
```

Correspondence with Kotlin:

| Kotlin | Eiwa |
|---|---|
| `allPosts.addAll(posts)` | `allPosts.add(posts)` or `allPosts.addAll(posts)` |
| `listA + listB` | `listA + listB` (new `List<T>`) |
| `list + element` | `list + element` (new `List<T>`) |

Rules:
- `add`/`addAll` take an immutable `List<T>`. To append a `MutableList<T>`, freeze it first: `allPosts.add(other.freeze())`.
- Overload resolution distinguishes the element from the list by type: `single.add(2)` appends one element, `single.add([2])` appends the contents of `[2]`.
- The only ambiguity is intentional: on a `MutableList<List<Int>>`, passing a `List<Int>` matches the *element* overload (it becomes one nested element), exactly as Kotlin would treat `add` vs `addAll` distinctly.

---

### 7.7 Slicing Lists — `slice`, `skip`, `take`, `skipLast`, `takeLast`

Both `List<T>` and `MutableList<T>` implement the `Slicable<T>` contract (`src/std/core.ei`), backed by the `Slicing` skill (`src/std/collections.ei`). `slice` is the single primitive — every other method delegates to it:

```kotlin
init {
    val posts = ["a", "b", "c", "d", "e"]

    assert(posts.slice(1, 3).toString() == "[b, c]")
    assert(posts.skip(1).take(2).toString() == "[b, c]")
    assert(posts.skip(2).toString() == "[c, d, e]")
    assert(posts.take(2).toString() == "[a, b]")
    assert(posts.skipLast(1).toString() == "[a, b, c, d]")
    assert(posts.takeLast(2).toString() == "[d, e]")

    // Works on MutableList receivers too (still returns List)
    val m = posts.mut()
    assert(m.skip(1).take(2).toString() == "[b, c]")
}
```

Correspondence with Kotlin (`skip` is Eiwa's name for Kotlin's `drop`):

| Kotlin | Eiwa |
|---|---|
| `list.drop(n)` | `list.skip(n)` |
| `list.take(n)` | `list.take(n)` |
| `list.dropLast(n)` | `list.skipLast(n)` |
| `list.takeLast(n)` | `list.takeLast(n)` |
| `list.subList(from, to)` | `list.slice(from, to)` |

Rules:
- `slice(from, to)` takes `from` inclusive and `to` exclusive, clamped to `[0, size]` — out-of-range bounds yield `[]` instead of throwing.
- Every method returns a **new** immutable `List<T>`; the receiver is never mutated (check `.size()` afterwards — it is unchanged).
- Custom `type`s with `size()` and `get(index)` can reuse the same behavior by implementing `Indexed<T>` and composing `+ Slicing`.

---

## 8. Ternary Operators

Eiwa provides standard ternary conditional expressions and a unique short ternary operator to simplify conditional value assignments.

### 8.1 Standard Ternary Operator

The standard ternary operator uses the classic `condition ? true_expr : false_expr` syntax:

```kotlin
fun max(a: Int, b: Int): Int {
    return (a > b) ? a : b
}
```

* **Type Safety:** The type of the ternary expression is inferred as the common compatible type of both branches. If the branches have incompatible types, the compiler will fail with a `TypeError`.
* **Right-Associativity:** The operator associates to the right, meaning nested ternaries parse naturally:
```kotlin
// In Eiwa, this evaluates as: a ? b : (c ? d : e)
val result = a ? b : c ? d : e
```

### 8.2 Short Ternary Operator

The short ternary operator `condition ? true_expr` omits the else branch. When the condition is false, it implicitly returns `null`:

```kotlin
fun getAdminRole(isAdmin: Bool): String? {
    return isAdmin ? "Administrator"
}
```

* **Nullable Union Return Type:** Because a short ternary returns `null` when false, its type is automatically promoted to a Union Type with `Null` (e.g. `String?`).
* **Nesting Flattening:** If the positive branch is already a nullable type (like `String?`), the return type is flattened to `String?` rather than nesting (e.g., `String??`).
* **Void Safety:** Since returning `null` implies a value payload, you cannot use expressions returning `Void` inside a short ternary.
```kotlin
// THIS IS A COMPILATION ERROR:
cond ? print("hello") 
```

---

## 9. Operator Overloading via Modifiers

Kotlin allows you to overload mathematical operators (like `+` and `-`) by naming a function `plus` or `minus`. Eiwa takes this a step further to prevent accidental overloads.

In Eiwa, naming a function `plus` is not enough. You **must** explicitly tag the function with the `operator` modifier. This acts as a clear contract to anyone reading the code that this function fundamentally alters the language's math operations for that type.

```kotlin
type Vector(val x: Int, val y: Int) {
    
    // The 'operator' modifier is MANDATORY.
    operator fun plus(other: Vector): Vector {
        return Vector(this.x + other.x, this.y + other.y)
    }
}

init {
    val v1 = Vector(1, 2)
    val v2 = Vector(3, 4)
    val v3 = v1 + v2 // Automatically calls v1.plus(v2)
}
```

---

## 10. Pattern Matching (when Expressions)

Eiwa supports Kotlin-style `when` expressions for flexible conditional branching. It can act both as an expression (evaluating to a value) or as a statement (for side effects).

### 10.1 Basic Usage (With Subject)
You can match a subject expression against multiple values separated by commas:

```kotlin
val code = 404
val message = when (code) {
    200 -> "OK"
    401, 403 -> "Unauthorized Access"
    404 -> "Not Found"
    else -> "Unknown Error"
}
assert(message == "Not Found")
```

* **Exhaustiveness:** If `when` is used as an expression (to assign a value), the `else` branch is **mandatory**. If used as a statement, `else` is optional. Exception: a `when` over a closed `union` is checked exhaustive **without** `else` — a missing member is a positioned `TypeError`, as a statement and as a value (see §11.10).

### 10.2 Smart Casting via Type Check
Eiwa integrates pattern matching with its contract-based polymorphism. If you match a stable variable against a type using `is Type`, the variable is automatically **smart-cast** inside that branch's scope:

```kotlin
contract Shape
type Circle(val radius: Int) : Shape
type Square(val side: Int) : Shape

fun printArea(shape: Shape) {
    when (shape) {
        is Circle -> {
            // 'shape' is smart-cast to Circle here
            print("Circle Area: " + (shape.radius * shape.radius).toString())
        }
        is Square -> {
            // 'shape' is smart-cast to Square here
            print("Square Area: " + (shape.side * shape.side).toString())
        }
        else -> print("Unknown shape")
    }
}
```

### 10.3 Subjectless when
If you omit the subject, the `when` expression acts as a cleaner alternative to `if-else if-else` chains. Each branch condition must evaluate to a `Bool`:

```kotlin
val x = 10
val y = 20

when {
    x > y -> print("x is greater")
    x < y -> print("y is greater")
    else -> print("they are equal")
}
```

---

## 11. The Composition Type System: `type`, `contract` & `skill`

> **Since Phase 41 / ADR 25:** Eiwa uses a composition-based type system. There are no classes — `class`, `open`, `abstract` and `override` were removed from the language.

Eiwa has **no implementation inheritance**: no superclasses, no abstract classes, no `extends`. Instead, the type system is built on five declaration types, each with a single responsibility:

| Declaration | Owns state? | Has implementation? | Can be instantiated? |
|-------------|:-----------:|:-------------------:|:--------------------:|
| `type`      | ✅ Yes       | ✅ Yes               | ✅ Yes                |
| `object`    | ✅ (static)  | ✅ Yes               | ❌ (singleton)        |
| `contract`  | ❌ No        | ❌ No                | ❌ No                 |
| `skill`     | ❌ No        | ✅ Yes               | ❌ No                 |
| `enum`      | —           | —                   | ✅ Yes                |
| `union`     | ❌ No        | ✅ (synthesized)    | ❌ No                 |

### 11.0 Coming from Other Languages

If you know Kotlin, Java, Rust or Scala, these concepts will feel familiar — but watch the differences:

| Eiwa | Closest concept | Key difference |
|--------|-----------------|----------------|
| `type` | `class` (Kotlin/Java/C#) | Cannot be extended. There is no `open`, no subclassing — ever. |
| `contract` | `interface` (Java/C#), `trait` signature part (Rust) | Pure signatures only. Contracts cannot require or extend other contracts — conformance is always flat. |
| `skill` | `trait` (Rust/Scala), `mixin` | A skill does **not** implement the contracts it requires. It only *borrows* them: required methods are supplied by the consuming `type`, not by the skill. |
| `object` | `object` (Kotlin), static-only class (Java/C#) | A true singleton with identity — it can hold mutable static state, not just static methods. |
| `union` | `sealed class` hierarchy (Kotlin), `enum` with payload (Rust) | Closed sum: the member list is fixed at declaration. A `when` without `else` must cover every member, and serialization dispatches on the wire key. |

The mental shift is small but important: in Eiwa you never ask *"what does this type inherit from?"* — you ask *"which contracts does it implement (`:`) and which skills does it compose (`+`)?"*

### 11.1 `type` — State and Identity

A `type` is the only declaration that holds instance state. It declares fields, constructors and methods, and composes behavior through two header operators:

* `:` — **implements** contracts
* `+` — **composes** skills

```kotlin
type Button
    : Drawable, Serializable
    + Clickable
    + Hoverable {
    // ...
}
```

#### Body Fields (`var` / `val` in the `type` body)

Besides the primary-constructor properties, a `type` may declare **body fields**: `var`/`val`
declared inside the type body (Kotlin-style). They are **not** constructor arguments — their
initializers run once at construction, in declaration order, with `this` available (so an
initializer can reference constructor params/properties and earlier fields).

```kotlin
type Counter(val base: Int) {
    var count: Int = 0              // mutable body field
    val label: String = "counter"   // immutable body field
    var doubled: Int = this.base * 2   // initializer references ctor property
    var note: String?               // nullable: initializer omitted → defaults to null

    fun inc() { this.count = this.count + 1 }
}

val c = Counter(10)   // fields are NOT ctor args
c.inc()               // c.count == 1, c.doubled == 20, c.note == null
```

Rules (Kotlin-inspired):
- `val` body fields **require** an initializer.
- `var` body fields of **non-nullable** type **require** an initializer.
- `var`/`val` of **nullable** type may omit the initializer → defaults to `null`.
- Assigning to a `val` body field is a compile-time error (`Cannot assign to constant property`).

#### `init {}` blocks in `type`

A `type` may declare `init {}` block (Kotlin-style). Use it for constructor logic — validate invariants, derive state, fail fast. It runs after all fields (primary + body) at construction, with `this` available:

```kotlin
type Counter(val base: Int) {
    var count: Int = 0

    init {
        this.count = this.base + 1
        if (this.base < 0) {
            throw InvalidError("base must be >= 0")
        }
    }
}
```

Rules: one `init` per `type`, no `return`, no `task`/`await`/`sleep` (ctors are synchronous); access fields via `this.` (`this.` optional).

#### `init {}` in `object`

An `object` may declare one `init {}` block for startup logic. It runs once at startup after member vars. No `this` in objects — access members qualified (`Config.mode`):

```kotlin
object Config {
    var mode: String = "dev"

    init {
        Config.mode = "prod"
    }
}
```

### 11.2 `contract` — Behavioral Capabilities

A `contract` defines a pure API: method signatures only. No state, no constructors, no implementation, no instantiation. Contracts are how Eiwa does polymorphism.

```kotlin
contract Drawable {
    fun draw()
}
```

For empty **marker contracts** (used only for tagging and `is` checks), the braces are optional:

```kotlin
contract Shape

type Circle(val radius: Int) : Shape
```

A type implementing a contract must `implement` every method:

```kotlin
type Button : Drawable {
    implement fun draw() {
        println("drawing button")
    }
}
```

### 11.3 `skill` — Reusable Behavior

A `skill` contains implementation but no state and no identity. It cannot be instantiated. A skill may **require** contracts using `:`, but it does *not* implement them — the required methods are provided by the consuming type:

```kotlin
skill Shadow : Drawable {

    fun drawShadow() {
        // ...
    }

    fun render() {
        draw()       // provided by the consuming type
        drawShadow()
    }
}
```

A type may compose a skill **only if it implements every contract the skill requires**:

```kotlin
// ✅ Valid — Button implements Drawable, which Shadow requires
type Button : Drawable + Shadow {
    implement fun draw() {
        println("drawing button")
    }
}
```

```kotlin
// ❌ Invalid — missing the required contract
type Button + Shadow
// Compile error:
// Skill 'Shadow' requires contract 'Drawable'.
// Type 'Button' does not implement it.
```

### 11.4 Resolving Skill Conflicts

If two composed skills declare the same member, the compiler reports an ambiguity. The type resolves it explicitly with an `implement` and a qualified call:

```kotlin
skill MouseInput { fun click() { println("mouse") } }
skill TouchInput { fun click() { println("touch") } }

type Button + MouseInput + TouchInput {
    implement fun click() {
        MouseInput.click()
    }
}
```

### 11.5 Exceptions Without Hierarchy

There is no `Exception` base class. Any type that implements the `Throwable` contract can be thrown and caught:

```kotlin
contract Throwable {
    fun message(): String
}

type AssertionException(private val text: String) : Throwable {
    implement fun message(): String {
        return text
    }
}

throw AssertionException("Assertion failed")

catch (e: Throwable) {
    println(e.message())
}
```

### 11.6 System Contracts & Automatic Type Synthesis

Eiwa comes with core contracts and skills defined:

* `contract Stringable { fun toString(): String }`
* `contract Equatable { operator fun equals(other: Stringable): Bool }`
* `contract Hashable { fun hashCode(): Int }`
* `skill Echoable : Stringable { fun echo() { println(this.toString()) } }`

**Automatic Synthesized Implementations**
Every user-defined `type` and `object` automatically implements `Stringable`, `Equatable`, and `Hashable`. If a `type` does not supply custom implementations, the compiler synthesizes them automatically at compile-time:
* `toString()` — formats as `TypeName(prop1=val1, prop2=val2)`
* `equals(other)` — structural equality check comparing all non-closure properties
* `hashCode()` — combines hash codes across non-closure properties

```kotlin
type Person(val name: String, var age: Int)

init {
    val p1 = Person("Alice", 30)
    val p2 = Person("Alice", 30)

    // Automatic toString synthesis
    assert(p1.toString() == "Person(name=Alice, age=30)")

    // Automatic equals synthesis
    assert(p1 == p2)

    // Automatic hashCode synthesis
    assert(p1.hashCode() == p2.hashCode())

    // Skill Echoable echo helper
    p1.echo()
}
```

### 11.7 Design Principles

1. **Types own state.** Only `type` declarations contain instance state.
2. **Contracts define capabilities.** Behavior only — never storage or implementation.
3. **Skills provide reusable behavior.** Implementation without state, depending on contracts supplied by the consuming type.
4. **Composition replaces inheritance.** Code reuse comes exclusively from skills; polymorphism comes exclusively from contracts.

### 11.8 Implicit `this` Member Access (Optional `this.`)

Inside `type` methods and receiver lambdas (`T.() -> Void`), the `this.` prefix is **optional** when reading properties, reassigning mutable fields, or calling sibling methods:

```kotlin
type ApplicationCall(val conn: ServerConnection, val request: Request) {
    fun respond(status: HttpStatus, contentType: String, body: String) {
        conn.writeResponse(status, contentType, body) // No 'this.' needed!
    }

    fun respondText(body: String, status: HttpStatus = HttpStatus.OK) {
        respond(status, "text/plain", body) // Calling sibling method without 'this.'
    }
}
```

**Parameter Shadowing Rule:**
If a method parameter or local variable shares the same name as a property, the local variable takes precedence. Use explicit `this.name` to access the instance property:

```kotlin
type Counter(var count: Int = 0) {
    fun setCount(count: Int) {
        this.count = count // 'this.count' refers to property, 'count' to the parameter
    }
}
```

### 11.9 First-Class Enum Types (`enum`)

`enum` declarations define strongly typed, closed sets of constant variants with zero-overhead native compilation:

```kotlin
enum Direction { NORTH, EAST, SOUTH, WEST }
enum LogLevel { TRACE, DEBUG, INFO, WARN, ERROR, OFF }
```

**Synthesized Enum Members & Capabilities:**
Every `enum` variant automatically provides built-in properties and contracts synthesized by the compiler:
- `name: String`: The string identifier of the variant (e.g. `"NORTH"`).
- `ordinal: Int`: Zero-based integer index of the variant (e.g. `0`).
- `values(): List<EnumType>` (alias `list()`): Returns a collection containing all enum instances.
- `byName(name: String): EnumType?`: Static lookup by variant identifier — returns the variant on exact match, `null` if not found (or if the argument is `null`).
- `byOrdinal(ordinal: Int): EnumType?`: Static lookup by zero-based index — returns the variant if `0 <= ordinal < size`, `null` if out of bounds.
- Conformance to `Stringable`, `Equatable`, and `Hashable`.
- Exhaustive pattern matching via `when (x)`.

```kotlin
val d = Direction.NORTH
assert(d.name == "NORTH")
assert(d.ordinal == 0)

when (d) {
    Direction.NORTH -> println("Heading North")
    Direction.EAST  -> println("Heading East")
    else            -> println("Other heading")
}
```

**Static lookup & introspection (`byName`, `byOrdinal`, `list`):**

```kotlin
val n = Direction.byName("EAST")
assert(n != null)
assert(n?.ordinal == 1)

assert(Direction.byName("UNKNOWN") == null)
assert(Direction.byOrdinal(10) == null)
assert(Direction.byOrdinal(-1) == null)

val all = Direction.list() // alias: Direction.values()
assert(all.size() == 4)
assert(all[0].name == "NORTH")
```

#### Typed Enum Values (`enum E: T`)

An enum may declare the static type of its variant values with `: T`:

```kotlin
enum HttpStatus: Int {
    OK = 200,
    CREATED = 201,
    NOT_FOUND = 404
}

val code = HttpStatus.NOT_FOUND.value // Int
val status = HttpStatus.byValue(404)  // HttpStatus? (OK for scalar value types)
```

Rules:
- `T` is the **static type of every variant value** (`Int`, `String`, `Bool`,
  `Double`, a concrete non-generic `type`, or a `contract`). It is not a
  contract implemented by the enum itself: `Vehicles.BMW` is a `Vehicles`,
  and `Vehicles.BMW.value` is the declared `Vehicle`. Unions, generic
  instances, nullable types and function types are rejected (v1).
- When the header is present, **every** variant requires `= expr`; missing a
  value, or using `=` on an untyped enum, is a positioned `TypeError`. Plain
  enums (`enum Direction { NORTH, EAST }`) keep the original no-value form.
- `expr` may be a literal (including unary `-` on numeric literals) or a
  constructor call. Values are evaluated **once at startup**, before
  `object` initializers and user `init`, in declaration order; function/method
  calls and direct references to object/global members, variables and another
  enum's variants/values are rejected by the checker (v1 guarantees no
  dependency on uninitialized startup state).
- Each variant exposes `.value: T`, a shared singleton (mutating a mutable
  value is visible everywhere). `.name`, `.ordinal`, `toString()`/template
  interpolation and `when`/`==` keep using the variant identity/name; comparisons
  between enums stay identity comparisons, and there is **no implicit
  conversion** between an enum and its value type.
- `Enum.byValue(v: T): Enum?` is synthesized only for scalar value types
  (`Int`, `String`, `Bool`, `Double`) and mirrors `byName`/`byOrdinal`
  (nullable lookup, exact equality). For `type`/`contract`-valued enums use
  `.value`, `byName` and `byOrdinal`.
- Variant names must be unique in every enum. Duplicate **scalar literal**
  values are a compile-time error; duplicate non-scalar values are not
  statically checked.
- Enums are not `Serializable` in v1 (no synthesized enum serde).

```kotlin
contract Vehicle { fun describe(): String }

type Car(val model: String) : Vehicle {
    implement fun describe(): String = "car:" + this.model
}

type Bike(val cc: Int) : Vehicle {
    implement fun describe(): String = "bike:" + this.cc.toString()
}

enum Vehicles: Vehicle {
    BMW = Car("BMW"),
    CALOY = Bike(1)
}

val v = Vehicles.BMW.value // Vehicle (fat pointer)
assert(v.describe() == "car:BMW")
```

`std.http` uses this feature: `enum HttpStatus: Int` maps to `.value`, and
`HttpStatus.byValue(code)` handles the reverse lookup (`httpStatusCode` /
`httpStatusFromCode` remain as thin compatibility wrappers).

### 11.10 Closed Unions (`union`)

A `union` is a closed sum: a value of exactly one of N member types, each
with its own payload. Unlike open `contract` polymorphism (any module can add
implementors) or open union types (`String | Int`, §5.1), the member list is
fixed at declaration — so the compiler checks exhaustiveness and generates
serialization dispatch.

```kotlin
type Goto(val url: String, val waitUntil: String, val timeoutMs: Int) : Serializable
type Collect(val selector: String, val fields: Map<String, FieldDef>) : Serializable
type Paginate(val selector: String, val maxPages: Int) : Serializable

union Step {
  Goto, Collect, Paginate
}
```

Rules:
- Members must be concrete `type`s implementing `Serializable`, declared
  before the union. Primitives, generics and nested unions are rejected (v1).
- A member value flows into the union implicitly: `val s: Step = Goto(...)`,
  `fromJson<Step>(raw)`, returns, call arguments and reassignment.
- The wire format is externally tagged with a single-key object:
  `{"goto": {"url": "..."}}`. The key is the lowercased member name,
  overridable per member with `@Alias("go")` (the same annotation used for
  fields, §21.5). Serialization emits only the active variant's fields.
- A missing key, an object with 0 or 2+ keys, or an unknown tag throws
  `Exception` with the expected keys in `message()`; a missing required
  field inside the payload throws recursively under the same
  `Missing required field` contract as `type` deserialization.
- `when` over a union value must cover every member — no `else` needed, and
  a missing member is a positioned `TypeError`, as a statement AND as a
  value. Branches smart-cast like `is` checks (§10.2):

```kotlin
val label = when (s) {
  is Goto -> "goto:" + s.url
  is Collect -> "collect:" + s.selector
  is Paginate -> "paginate:" + s.maxPages.toString()
}
```

- A union value does **not** implement `Serializable` as a contract: passing
  it where `Serializable` is expected (e.g. `serializeJson(s)`) is rejected,
  so the tag is never silently dropped. Serialize through `s.serialize()`
  plus `serializeJsonValue` (or `t.toYaml()`-style helpers over `SerdeValue`):

```kotlin
import { fromJson, serializeJsonValue } from "std.json"

type Pipeline(val name: String, val steps: List<Step>, val required: List<String>) : Serializable

val pipe = fromJson<Pipeline>(raw)
val back = fromJson<Pipeline>(serializeJsonValue(pipe.serialize()))
```

`List<Step>`, `Map<String, Step>` and direct `Step` fields all dispatch
element-wise.

### 11.11 Anonymous unions (`A | B`)

When a member set is used once, the `union` declaration can be skipped:
any closed set of member types works inline, with the same dispatch and
exhaustiveness rules as a declared `union`.

```kotlin
fun label(s: Goto | Collect): String {
  return when (s) {
    is Goto -> "goto:" + (s as Goto).url
    is Collect -> "collect"
  }
}

val s: Goto | Collect = Goto("https://x/", "load", 5000)
assert(s is Goto)
assert(label(s) == "goto:https://x/")
```

Anonymous unions compose in locals, params, returns, `List<Goto | Collect>`
and `Map<String, Goto | Collect>`; `is`/`as` narrow like §10.2, and a `when`
without `else` must cover every member. For JSON they use the same
single-key wire format as §11.10 (`fromJson<Goto | Collect>(raw)`).

Rules (v1):
- Members are reference `type`s plus `String`, `Int`, `Double` and `Bool`.
  Wire keys are fixed lowercase (`Goto` → `"goto"`, `Int` → `"int"`); there
  is no `@Alias` inline. Identity is nominal (`Int(5)` is not `Double(5.0)`),
  and `0` is a value, not `null` (scalars ride heap cells).
- Declared unions and anonymous unions with the same members are
  distinct types — mixing them is a compile-time error, as is a scalar
  member in a declared `union`.
- Narrowed scalar use works after `if (s is Int)` and in single-`is`
  `when` branches (rebound unboxed; `Custom` members keep no-rebind).
  `.equals` with a `Double` member is a loud runtime error.

---

## 12. Objects & Boundless Namespaces

Objects allow grouping static variables and functions under a type namespace. In Eiwa, this is declared using the `object` keyword.

### 12.1 Named Standalone Objects (Singletons)
You can also declare standalone named `object` blocks which act as singletons or modules:

```kotlin
object Database {
    var queryCount = 0
    
    fun execute(query: String): String {
        this.queryCount = this.queryCount + 1
        return "Result of: " + query
    }
}

init {
    assert(Database.queryCount == 0)
    val result = Database.execute("SELECT * FROM users")
    assert(Database.queryCount == 1)
}
```

### 12.2 Type-Bound Objects
An anonymous `object` block that immediately follows or precedes a `type` definition binds its members to the type namespace.

#### Same-Line Syntax Constraint
To emphasize that the type-bound object/type definition is a continuation of the type/object scope, Eiwa enforces that the anonymous block **must start on the same line** as the closing brace `}` of the sibling block. Separating them with a newline will trigger a compile-time syntax error.

#### Type-First Declaration
When the type is declared first, the anonymous `object` block is declared immediately after the type closing brace `} object {`:

```kotlin
type File(val path: String) {
    fun read(): String {
        return "Content of " + this.path
    }
} object {
    val defaultPath = "/tmp/eiwa.txt"
    
    fun create(path: String): File {
        return File(path)
    }
}

init {
    // Access static members directly on the type name
    val path = File.defaultPath
    val file = File.create(path)
    
    // Access instance methods on the instantiated type
    assert(file.read() == "Content of /tmp/eiwa.txt")
}
```

#### Object-First Declaration (Vice-Versa)
Alternatively, you can declare the named `object` first, followed immediately by the anonymous `type` definition on the same line `} type(...) {`:

```kotlin
object Configuration {
    val defaultPrefix = "SYS_"
    var loadCount = 0
    
    fun createSystem(name: String): Configuration {
        Configuration.loadCount = Configuration.loadCount + 1
        return Configuration(Configuration.defaultPrefix + name)
    }
} type (val name: String) {
    fun getFormatted(): String {
        return "Config:" + this.name
    }
}

init {
    // Access static members on the object/type namespace
    assert(Configuration.loadCount == 0)
    val config = Configuration.createSystem("DB")
    assert(Configuration.loadCount == 1)
    
    // Access instance methods on the created configuration instances
    assert(config.getFormatted() == "Config:SYS_DB")
}
```

---

## 13. Implicit Returns & Expression Bodies

Like Kotlin, Eiwa heavily favors expressions. If a function is simple enough, you don't need curly braces or a `return` keyword.

```kotlin
// Traditional block body
fun multiply(a: Int, b: Int): Int {
    return a * b
}

// Expression body (Type is inferred implicitly)
fun multiply(a: Int, b: Int) = a * b
```

---

## 14. Default Parameters & Named Arguments

Eiwa supports default values for parameters in functions, methods, and type constructors, as well as **Named Arguments** at call sites. This allows omitting unneeded arguments, passing arguments out of order, and crafting highly readable APIs and HTML/UI DSLs.

```kotlin
// Function with default parameters
fun greet(name: String, greeting: String = "Hello", punctuation: String = "!"): String {
    return greeting + ", " + name + punctuation
}

type Server(val host: String = "127.0.0.1", val port: Int = 8080)

init {
    // 1. Positional call using default values
    print(greet("Alice")) // "Hello, Alice!"

    // 2. Named Arguments call (specifying only non-default parameters by name)
    print(greet(name = "Bob", punctuation = "!!!")) // "Hello, Bob!!!"

    // 3. Named Arguments out of order
    print(greet(greeting = "Welcome", name = "Charlie")) // "Welcome, Charlie!"

    // 4. Named Arguments with type constructors
    val s1 = Server(port = 3000) // host defaults to "127.0.0.1"
}
```

### 14.1 Combining Named Arguments with Trailing Lambdas

When creating Domain-Specific Languages (DSLs) like HTML or UI trees, Named Arguments combine seamlessly with Receiver Lambdas:

```kotlin
meta(charset = "UTF-8")
link(rel = "stylesheet", href = "/styles.css")

body(class = "bg-slate-900 text-white p-8") {
    div(class = "container mx-auto") {
        h1("Welcome to Eiwa!", class = "text-3xl font-bold")
    }
}
```

Statically typed defaults and named arguments are validated during type checking. If a caller omits an argument that has a default value, the type checker automatically clones and injects the default expression into the target parameter slot before code generation.

### 14.2 Varargs (`T...`)

A function, method, or `type` primary constructor can accept a variable number of trailing arguments by marking its **last** parameter with a `...` suffix on the type. Inside the body, the parameter is a `List<T>`; at the call site, every positional argument beyond the fixed ones is collected into that list.

```kotlin
fun sum(numbers: Int...): Int {
    var total = 0
    for (numbers) { n -> total = total + n }   // numbers: List<Int>
    return total
}

fun greet(greeting: String, names: String...): String {
    var out = greeting
    for (names) { name -> out = out + ", " + name }
    return out + "!"
}
```

**Call site** — pass any number of trailing values:

```kotlin
assert(sum() == 0)          // empty list
assert(sum(1, 2, 3) == 6)   // List<Int> = [1, 2, 3]

assert(greet("Hi", "Ana") == "Hi, Ana!")
assert(greet("Yo", "Leo", "Bob") == "Yo, Leo, Bob!")
```

**Constructors** — the same syntax works on the last property of a `type` primary constructor. The field is stored as an immutable `List<T>`:

```kotlin
type CarSemaphore(val id: String, var status: Int = 0, val deps: Semaphore...) {
    fun count(): Int = this.deps.size()
}

val empty = CarSemaphore("c0")          // deps == [], status == 0
val full = CarSemaphore("c1", 1, s1, s2) // deps == [s1, s2]
assert(full.count() == 2)
assert(full.deps[0] == s1)
```

**Rules:**
- `...` may only be on the **last** parameter, and the parameter must have a type.
- The element type `T` is what the compiler requires at each trailing call argument.
- Inside the body, the varargs parameter is an immutable `List<T>` — iterate, index, or call `.size()`.
- Calling with zero trailing arguments yields an empty list.
- Works on top-level functions, `type`/`object`/`skill` methods, and `type` primary-constructor properties.

```kotlin
// ❌ Invalid — `...` must be the last parameter
fun bad(a: Int..., b: Int) { }

// ❌ Invalid — each trailing argument must be compatible with T
sum("not a number") // TypeError
```

**Variadic FFI in `lib` blocks.** The same `T...` syntax on a `lib` declaration maps to a C **variadic function**: the trailing arguments are forwarded directly to the C `...` (no `List` wrapping), letting you call `curl_easy_setopt`, `printf` and friends natively:

```kotlin
@Link("curl")
@Header("<curl/curl.h>")
lib NativeHttp {
    @Alias("curl_easy_setopt")
    fun curlEasySetopt(curl: Pointer, option: Int, value: Pointer...): Int
}

NativeHttp.curlEasySetopt(curl, CURLOPT_URL, url.ptr)          // char* tail
NativeHttp.curlEasySetopt(curl, CURLOPT_FOLLOWLOCATION, 1)     // long tail
```

The compiler excludes the varargs parameter from the fixed signature and declares the function as variadic, matching the `...` prototype from the included header.

---

## 15. Lambda Expressions & Higher-Order Functions

Eiwa supports functional programming paradigms via lambdas (anonymous function literals) and Higher-Order Functions (functions that accept functions as arguments or return them).

### 15.1 Function Types
A function type represents a reference to a function. Its syntax is `(ParamType1, ParamType2, ...) -> ReturnType`.

```kotlin
// Declaring a variable holding a function that takes two Ints and returns an Int
val sum: (Int, Int) -> Int = { x: Int, y: Int -> x + y }

// Invocations are natural
val result = sum(10, 20)
assert(result == 30)
```

### 15.2 Lambda Literals & Implicit `it`
Lambdas are enclosed in curly braces `{}`. If a lambda has parameters, they are declared before the arrow `->`. If the lambda has only one parameter, you can omit its declaration and access it via the implicit name `it`.

```kotlin
// Explicit parameter
val double = { x: Int -> x * 2 }

// Implicit 'it' parameter (type inferred as Int from the context)
val triple: (Int) -> Int = { it * 3 }

assert(triple(5) == 15)
```

### 15.3 Scope Capturing (Closures)
Lambdas can capture variables from their surrounding lexical scope. If a captured variable is mutable (`var`), the Eiwa compiler automatically wraps it in a heap-allocated box so that changes are visible both inside the lambda and in the outer scope, even after the outer function exits.

```kotlin
fun makeCounter(): () -> Int {
    var count = 0
    return {
        count = count + 1
        count
    }
}

init {
    val counter = makeCounter()
    assert(counter() == 1)
    assert(counter() == 2)
}
```

### 15.4 Trailing Lambdas & DSLs
If the last parameter of a function is a function type, the lambda expression can be passed outside of the function call parentheses. If it is the only parameter, the parentheses can be completely omitted. This is extremely powerful for building clean DSLs:

```kotlin
type HTMLBuilder {
    var content: String = ""
    fun body(init: () -> String) {
        this.content = this.content + "<body>" + init() + "</body>"
    }
}

fun html(init: HTMLBuilder.() -> Void): String {
    val builder = HTMLBuilder()
    init(builder)
    return "<html>" + builder.content + "</html>"
}

init {
    // Parentheses are completely omitted for the trailing lambda
    val result = html {
        body {
            "Hello Eiwa DSL!"
        }
    }
    assert(result == "<html><body>Hello Eiwa DSL!</body></html>")
}
```

### 15.5 Return Values & Static Prohibition of `return`
In Eiwa, the return value of a lambda expression is **always the value of its trailing expression**:

```kotlin
val addTen = { x: Int ->
    val base = 10
    base + x // The trailing expression is the return value
}
```

Using a bare `return` inside a lambda or `task { ... }` block is **statically forbidden** by the compiler:

```kotlin
val invalid = { x: Int ->
    return x * 2 // Compile-time error: 'return' is not allowed inside a lambda or task block
}
```

To return a value from a lambda, simply use the trailing expression.

For early exits, use `leave` with a value — local to the lambda (`return` stays forbidden there):

```kotlin
val f: (Int) -> Int = { x ->
    if (x < 0) {
        leave 0
    }
    x * 2
}
assert(f(5) == 10)
assert(f(-3) == 0)
```

Rules for `leave`:
- The `leave` value must be compatible with the lambda return type (or with the collected element type inside a value-`for`); a bare `leave` in a lambda requires a `Void` lambda.
- Bare `leave` inside a loop exits the innermost loop (no labels); in a statement loop, `leave v` is checked and discarded.
- `leave throw E(...)` diverges like a bare `throw` (never appends to a value-`for`, always compatible with the lambda type) and propagates out of the loop/lambda to the nearest `try`/`catch`.
- `leave` outside any loop or lambda is a compile-time error, as is `leave` inside `task {}` (synchronous code only). There is no `continue` — skipping an iteration is written with `if`/`else`.

### 15.6 Extension Functions
Eiwa allows you to extend existing types (including standard types like `String`, `Int`, `List<T>` or user-defined types) with new methods without modifying their original declaration or using inheritance.

Extension functions are declared by prefixing the function name with the receiver type: `fun ReceiverType.methodName(...)`. Inside the extension function, `this` refers to the receiver instance.

```kotlin
// Extending String with a custom helper
fun String.lastChar(): String {
    if (this.length == 0) {
        return ""
    }
    return this.substring(this.length - 1, this.length)
}

// Single-expression extension function
fun Int.squared(): Int = this * this

// Extending a custom type
type Point(val x: Int, val y: Int)

fun Point.manhattanDistance(): Int = this.x + this.y

init {
    val lang = "Eiwa"
    assert(lang.lastChar() == "a")

    val num = 7
    assert(num.squared() == 49)

    val p = Point(3, 4)
    assert(p.manhattanDistance() == 7)
}
```

#### Key Rules of Extension Functions:
- **Static Resolution:** Extension functions are resolved statically at compile time.
- **Member Priority:** If a member method with the exact same signature already exists on the type, the member method is called instead.
- **Zero Overhead:** Extension function calls `receiver.extFunc(a, b)` are desugared directly into static function calls `Type_extFunc(receiver, a, b)` with `this` passed as the first parameter.

---

## 16. C Interoperability & Annotations

Eiwa compiles to native code through LLVM, so integrating with native C libraries is seamless. You can declare a `lib` block to map C functions into Eiwa without writing any wrapper code.

### How FFI Works with LLVM
In Eiwa's LLVM backend, you do not need to parse or include C header files for symbol declaration. The `lib` block itself defines the function signatures in pure Eiwa (parameter count, parameter types, and return type). The compiler maps these to native LLVM function declarations (`declare i64 @time(ptr)`). At runtime (JIT via `dlsym`) or link-time (`eiwac build` via the system linker), the symbols are resolved directly from the operating system's `libc` (or external libraries specified via `@Link`).

Annotated `lib` blocks instruct the compiler and linker on how to process native C libraries:
- **`@Header` (C Header Reference & Documentation)**: Documents the origin header for standard C/POSIX bindings and provides include context when compiling vendored C sources.
- **`@Link` (Smart Linker Resolution via `pkg-config`)**: Instructs the Eiwa compiler to dynamically resolve library paths and flags using system `pkg-config` (e.g. `@Link("pq")` or `@Link("curl")`). The compiler automatically queries `pkg-config --cflags --libs` (searching standard OS and Homebrew `PKG_CONFIG_PATH` paths on macOS and Linux) and injects the appropriate `-I`, `-L`, and `-l` flags alongside preprocessor macros (`-DEIWA_USE_<NAME>`). If `pkg-config` is not available or doesn't find the package, it gracefully falls back to `-l<name>`.
- **`@Include` (Extra Include Directories)**: Appends a `-I<dir>` flag when compiling vendored C sources. Relative paths starting with `./` or `../` (e.g. `@Include("./native")`) are automatically resolved relative to the directory containing the `.ei` file.
- **`@Source` (Vendored C Sources)**: Appends a C source file to the compilation, e.g. `@Source("src/runtime/third_party/mylib/mylib.c")`. Use for vendored C libraries compiled together with the program.
- **`@Define` (Preprocessor Definitions)**: Appends a `-D<NAME>` or `-D<NAME=value>` flag when compiling vendored C sources, e.g. `@Define("MYLIB_BUFFER_SIZE=4096")`.
- **`@Alias` (Name Mapping)**: Placed on individual functions inside `lib` blocks to map Eiwa `camelCase` function names to the corresponding C `snake_case` library functions. Also accepted on `type` primary-constructor properties to rename the serialized field (see §21.5).
- **Nullable C returns**: Declare `lib` functions that can return `NULL` as `Pointer?`; callers must narrow (`if (p != null)`, `?:`, `!!`) before using the value as `Pointer`.
- **`@Int32` (32-bit C `int`, per position)**: Marks a C `int` position declared as Eiwa `Int` (Eiwa `Int` is always 64-bit). On a **parameter** it marks only that parameter; on the **function** it marks only the return. Marked positions are emitted as `i32`: arguments are truncated on the way in, and a 32-bit return is sign-extended back to 64-bit on the way out. Without it, a negative C `int` return arrives zero-extended (C `-1` reads as `4294967295`). Use it per position exactly where the C header says `int`; leave `long`, `size_t`, `ssize_t` and `time_t` unannotated (already 64-bit). Mixed-width signatures stay exact:

```kotlin
@Source("int_sign_helpers.c")
lib NativeSign {
    @Alias("eiwa_neg_one")
    @Int32
    fun negOne(): Int

    // C: long long eiwa_mix_int(int a, long long b, int c)
    @Alias("eiwa_mix_int")
    fun mixInt(@Int32 a: Int, b: Int, @Int32 c: Int): Int
}
```

Only `lib` parameters accept `@Int32`, and only on `Int` (see ADR 81).

### 16.1 Self-Contained Library Bindings

A `lib` block is self-contained: everything the C toolchain needs to build the binding is declared next to it, with no hardcoded flags in the compiler:

```kotlin
// From the eiwa-lang/postgres package: src/native.ei
@Link("pq")
@Header("<libpq-fe.h>")
@Header("libpq/libpq_wrapper.h")
@Include("src/runtime/third_party/libpq")
lib NativePg {
    @Alias("PQconnectdb")
    fun connect(conninfo: Pointer): Pointer

    @Alias("PQfinish")
    fun finish(conn: Pointer): Void

    @Alias("PQstatus")
    fun status(conn: Pointer): Int
}
```

```kotlin
// http.ei (FFI declaration using Header, Link, and Alias)
@Link("curl")
@Header("<curl/curl.h>", "runtime/curl_helpers.h")
lib NativeHttp {
    @Alias("curl_easy_init")
    fun curlEasyInit(): Pointer
    
    @Alias("curl_easy_perform")
    fun curlEasyPerform(curl: Pointer): Int
    
    @Alias("curl_easy_cleanup")
    fun curlEasyCleanup(curl: Pointer): Void
}
```

### 16.2 Custom CLI C-Flags (`-I`, `-L`, `-l`, `-D`)

When building or running Eiwa applications, you can pass custom C compiler and linker flags directly to `eiwac run`, `eiwac build`, or `eiwac test`:

```bash
# Pass custom include (-I) and library (-L) search paths
eiwac run app.ei -I /opt/homebrew/opt/libpq/include -L /opt/homebrew/opt/libpq/lib

# Build a binary with custom C defines and linked libraries
eiwac build main.ei -I/usr/local/include -L/usr/local/lib -l custom -DDEBUG_MODE

# Run tests with custom C flags
eiwac test samples/tests/postgres_test.ei -I /opt/homebrew/opt/libpq/include
```

All four flag kinds are accepted both attached (`-I/dir`, `-lfoo`) and as a pair (`-I /dir`, `-l foo`). Compilation and link flags are kept separate: `-I` and `-D` are passed to C compilation; `-L`, `-l` and `-Wl,...` go to the link step only (so they never trigger "argument unused during compilation" warnings). The build compiles `@Source` C with the system C compiler (falling back to `zig cc` when none is found) and links with the same driver. Example for a library outside pkg-config:

```bash
eiwac build main.ei -L/opt/homebrew/opt/llvm@21/lib -lLLVM-21 \
    -Wl,-rpath,/opt/homebrew/opt/llvm@21/lib
```

### 16.2.1 Converting C Strings

C APIs return null-terminated `char*`. The `String` constructor's `length` parameter defaults to `strlen(ptr)`, so a null-terminated C string converts directly:

```kotlin
lib NativeFoo {
    @Alias("foo_greet")
    fun greet(): Pointer
}

val s = String(NativeFoo.greet())   // length inferred via strlen
println(s)
```

Pass an explicit length (`String(ptr, len)`) only when the C side is not null-terminated or you need an exact byte count (e.g. truncating random bytes).

*Compiler annotations (`@Alias`, `@Header`, `@Int32`, ...) are structural pragmas. User-defined annotations (`@Table`, `@Route`, ...) need no declaration — see §16.8.*

### 16.3 Compiler Options & Program Arguments

The compiler backend binary is **`eiwac`** (the `eiwa` command is the developer CLI, see Section 30).

```bash
eiwac <run|build|test> [options] [file.ei] [program args...]

Options:
  --backend=llvm     Use the LLVM backend (default)
  --release          Optimized build (-O3)
  -o <name>          Output binary name/path (build command)
  --module-path <d>  Extra directory to resolve imports (repeatable)
  --aot              run: compile to a cached native binary and execute it
                     instead of JIT (used by `eiwa run` for projects)
  --no-cache         Disable the incremental cache (legacy single-module path)
  -h, --help         Show help
```

> **Incremental cache (ADR 58):** `build` and `run --aot` reuse cached
> artifacts (`~/.eiwa/cache/bin`, `~/.eiwa/cache/objects`) keyed by content
> hashes — unchanged builds ~0.01s, entry-only edits ~0.3s. Override the
> cache root with `EIWA_CACHE_DIR`. See §30.7.

**Program arguments.** Extra positional arguments after the file are forwarded to the program by `eiwac run`. Programs read them through `std.process` (Section 17.1) — this works whether the program defines `init` or uses top-level statements:

```kotlin
import { Process } from "std.process"

init {
    val args = Process.args() // List<String>
    for (args) {
        println(it)
    }
}
```

```bash
eiwac run app.ei -x 1 --verbose   # Process.args() -> ["-x", "1", "--verbose"]
```

`Process.args()` returns the extra arguments after the file. `run` executes the program through the LLVM JIT (in-process), so the list starts at the first argument after the file.

**Module search paths.** With `--module-path <dir>`, bare imports that do not resolve relative to the importing file are looked up in each module path (in order). Root-relative imports (`.x`) and `std.*` packages are never affected. This is how the `eiwa` CLI wires external dependencies (Section 30) without the compiler knowing about `~/.eiwa`.

### 16.4 Custom Main Wrappers (`@MainWrapper`) — REMOVED (2026-08)

> The `@MainWrapper` mechanism was **removed** together with the stackful runtime (neco) — see
> ADR 48. With stackless coroutines the entry point is
> always `main`/`eiwa_test_main` directly: the task `Scheduler` is initialized and drained by
> `main` itself (via `Scheduler.run()` at the end), with no entry shims. Any `@MainWrapper` use
> in code is now ignored (unknown annotation is inert metadata).

### 16.5 C Function Pointers (`funPointer { lambda }`)

Some C APIs take a callback as a function pointer (e.g. libcurl's write callback, `signal`, `qsort`). Eiwa builds a C function pointer from an inline lambda with `funPointer { ... }` — the Kotlin/Native `staticCFunction` equivalent. The lambda must:

- declare its parameter types explicitly (they become the C signature),
- **not capture** outer variables — a C function pointer has no context; keep state in the `user data` argument the C API provides.

```kotlin
fun writeCallback(contents: Pointer, size: Int, nmemb: Int, userp: Pointer): Int {
    // delegate a large body to a named top-level function
}

NativeHttp.curlEasySetopt(curl, CURLOPT_WRITEFUNCTION,
    funPointer { contents: Pointer, size: Int, nmemb: Int, userp: Pointer ->
        writeCallback(contents, size, nmemb, userp)
    })
```

The compiler lifts the lambda into a synthetic function, generates a C trampoline (`eiwa_cb_<name>`) that forwards to it, and the expression evaluates to the trampoline's address (`Pointer`). Large bodies can delegate to a named function from inside the lambda.

### 16.6 Native Memory Slots (`Memory.alloc<T>` & `IntVar`)

To call a C function that **writes through a pointer** (an out-parameter — e.g. `curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &code)`), Eiwa allocates a small GC slot and passes its address. This is the Kotlin/Native `memScoped { alloc<IntVar>() }` pattern.

```kotlin
type IntVar(val ptr: Pointer) {
    fun get(): Int = Standard.loadInt64(this.ptr)
    fun set(value: Int): Void = Standard.storeInt64(this.ptr, value)
}

object Memory {
    fun alloc<T>(block: (T) -> Void): T {
        val v = T(Standard.gcMalloc(8))   // monomorphized to IntVar(ptr)
        block(v)
        return v
    }
}
```

`Memory.alloc<T>` runs `block` with a typed view of a fresh 8-byte slot and returns the slot; `T` is the **slot type**, so `alloc<DoubleVar>` will work once that slot exists. Usage with a C out-parameter:

```kotlin
status = Memory.alloc<IntVar> {
    NativeHttp.curlEasyGetInfo(curl, CURLINFO_RESPONSE_CODE, it.ptr)   // C writes through it.ptr
}.get()                                                                 // read the value back
```

The slot is allocated through the Boehm GC, so no manual `free` is required.

### 16.7 Struct Access (`Pointer as Type` & `Pointer is Type`)

C APIs often pass a pointer to a struct whose fields you must read or write — e.g. libcurl's write callback hands you a `user data` pointer to a buffer. Eiwa reinterprets a raw `Pointer` as a `type` with `as`; the value becomes a **memory view** and field access reads/writes at the type's C layout offsets (every Eiwa `type` carries an 8-byte `_desc` header before its fields).

```kotlin
// Layout matches the C struct: { _desc, ptr, length }
type CString(var ptr: Pointer, var length: Int)

fun writeCallback(contents: Pointer, size: Int, nmemb: Int, userp: Pointer): Int {
    val s = userp as CString          // reinterpret the pointer as the type
    val n = size * nmemb
    val newData = Standard.gcRealloc(s.ptr, s.length + n + 1)
    Standard.memcpy(newData + s.length, contents, n)
    s.ptr = newData                   // var fields are writable through the view
    s.length = s.length + n
    return n
}
```

- `Pointer as Type` reinterprets **without checking** (the pointer must already point to that layout) — useful when the C API guarantees the type (e.g. a `user data` you configured yourself).
- `Pointer is Type` **checks the runtime descriptor** at the address and smart-casts, so `when (ptr) { is SomeType -> ptr.field }` works.
- `as` also performs **numeric casts** between `Int` and `Double` (`d as Int` truncates, `i as Double` converts) — no separate `.toInt()`/`.toDouble()` helper needed.
- Combined with `funPointer { ... }` (§16.5) and `Memory.alloc` (§16.6), this lets you bind C libraries that use callbacks, structs and out-parameters with **zero glue C** — `std.http` now calls libcurl directly.

### 16.8 User Annotations (`@Name` / `@Name("value")`)

Any `@Name` or `@Name("value")` on a `type`, `object`, field or method is preserved — **no declaration needed**. The compiler synthesizes three query methods per `type`/`object` (via the auto-injected `Annotable` contract, like `toString`): pure compile-time codegen, no runtime reflection (§ADR 75).

```kotlin
@Table("users")
@Route("/users")
type User(val name: String) {
    @Skip
    val password: String = ""

    @Validate("min=1")
    fun save(): Bool {
        return true
    }
}

init {
    val u = User("leo")

    // Type-level: value or "" — presence via != null
    // (@Skip carries "" but is still present, unlike a missing entry)
    val table = u.annotation("Table")?.value ?: ""
    assert(table == "users")
    assert(u.annotation("Missing") == null)

    // Field-level (constructor properties and body fields alike)
    assert(u.fieldAnnotation("password", "Skip") != null)
    assert(u.fieldAnnotation("password", "Skip")?.value == "")
    assert(u.fieldAnnotation("name", "Skip") == null)

    // Method-level
    assert(u.methodAnnotation("save", "Validate")?.value == "min=1")
    assert(u.methodAnnotation("save", "Nope") == null)
}
```

Rules:
- **One value max:** `@X` or `@X("v")`. More than one argument on a user annotation is a `TypeError`. Compiler annotations keep their arities (`@Header` takes two, etc.).
- **Reserved vs hidden:** `@Alias`, `@Embed`, `@Suspend`, `@Int32`, ... are compiler-known (exempt from the arity rule) and stay queryable — only `@Primitive` (backend layout) is hidden from the API.
- **Same source as serde:** `@Alias("user_name")` both renames the wire field (§21.5) and answers `fieldAnnotation("userName", "Alias")?.value`.
- **Override:** defining your own `implement fun annotation(name: String): Annotation?` wins over the generated one.

---

## 17. Standard Library Packages & Time API

Eiwa organizes its standard library into virtual packages starting with `std.`. The compiler automatically maps these to the language's internal SDK.

For example, manipulating Date and Time in Eiwa is done through the `std.time` package, which uses an ultra-fast **Epoch-First** architecture (inspired by Go). Instead of bloated objects containing Year/Month/Day properties, Eiwa's `Time` type is a zero-overhead wrapper around a simple Unix Epoch integer. 

```kotlin
import { Time, Duration, now, date, hours, minutes, seconds } from "std.time"

init {
    // Current time (machine epoch)
    val today = now()
    
    // Creating specific dates directly
    val birthday = date(1990, 7, 20)
    
    // Time mathematics uses Eiwa's native Operator Overloading
    val dur = hours(48)
    val future = birthday + dur // Birthday + 48 hours
    
    // Time difference returns a Duration
    val diff = today - birthday 
    print(diff.hours().toString())
    
    // Formatting uses the traditional standard
    print(future.format("YYYY-MM-DD HH:mm:ss"))
}
```

Because time math is just adding integers (`epoch + seconds`), it avoids the historic timezone bugs that plague other languages when dealing with daylight savings and calendar math. The `std.time` package makes all duration math explicit (e.g., `hours(2)`) and heavily leverages Operator Overloading for ergonomics.

### 17.1 Process API (`std.process`)

Process execution, program arguments and working-directory utilities. All internal buffers are allocated through the Boehm GC — user code never touches raw `malloc`.

```kotlin
import { Process } from "std.process"

init {
    // Run a shell command, returns the exit code
    val code = Process.exec("ls -la")

    // Run a command and capture stdout
    val commit = Process.capture("git rev-parse HEAD")

    // Program arguments (argv)
    val args = Process.args()
    for (args) {
        println(it)
    }

    // Working directory & path resolution
    Process.chdir("/tmp")
    val abs = Process.realpath("./file.txt") // String? (null if it doesn't exist)
}
```

---

## 18. Environment Variables (`std.env`)
The `std.env` module provides tools to load environment variables from `.env` files and interact with the process's environment. Like `std.core`, `std.io`, `std.system`, `std.exceptions`, `std.collections`, `std.time`, and `std.serde`, the `std.env` module is **implicitly imported** by the compiler into every program, so no `import` statement is required.

### 18.1 Loading `.env` files
Use `Env.load()` to load an environment configuration. If no path is provided, Eiwa looks for `.env` in the current directory. This returns `false` silently if the file is not found.

```kotlin
init {
    // Loads .env from current directory (returns true if loaded, false if not found)
    Env.load()
    
    // Or specify a custom path
    Env.load("configs/local.env")
}
```

### 18.2 Reading Variables
You can query variables using `Env.get`. If a get/check is performed before `Env.load()` is explicitly invoked, Eiwa automatically attempts to load the default `.env` file first.

```kotlin
init {
    // Nullable string retrieval
    val host: String? = Env.get("DB_HOST")
    
    // Retrieval with default fallback values (String, Int, Bool overloads)
    val port: Int = Env.get("DB_PORT", 5432)
    val database: String = Env.get("DB_NAME", "production")
    val isDebug: Bool = Env.get("DEBUG", false)
}
```

### 18.3 Global `env()` Helper
For fast, zero-boilerplate configuration lookup, Eiwa provides overloaded global `env()` helper functions (which delegate directly to `Env.get`):

```kotlin
init {
    // Nullable string retrieval
    val host: String? = env("DB_HOST")
    
    // Retrieval with default fallback values (String, Int, Bool overloads)
    val port: Int = env("DB_PORT", 5432)
    val database: String = env("DB_NAME", "production")
    val isDebug: Bool = env("DEBUG", false)
}
```

### 18.4 Modifying and Checking Variables
Eiwa allows setting, unsetting, and checking for the existence of environment variables:

```kotlin
init {
    // Check if variable exists
    if (Env.exists("API_KEY") == false) {
        Env.set("API_KEY", "default-secret-key")
    }
    
    // Unset a variable
    Env.unset("TEMP_TOKEN")
}
```

---

## 19. Native Testing

Eiwa has a first-class, built-in testing system. You don't need external libraries or complex test runners. Just create a file with the suffix `_test.ei`, write a `test` block, and use the `assert` macro.

```kotlin
// math_test.ei
import { add } from "math"

test "should add two numbers correctly" {
    val result = add(10, 5)
    assert(result == 15)
}
```

Then, run `eiwa test` in your terminal. The compiler will automatically discover, group, and run all your tests in an isolated native binary. Pass a file or directory to run a subset (`eiwa test test/profile_test.ei`), and use `--jobs N` to bound parallelism (default: CPU count; `EIWA_TEST_JOBS` sets the same, the flag wins).

## 20. Structured Concurrency & Parallelism (`task`, `await` & `Dispatchers`)

> **Note:** This section describes Eiwa's concurrency and parallelism API. The underlying runtime is
> **stackless coroutines** (Kotlin-style): the compiler transforms `task { }` bodies into **state
> machines** (heap `Continuation` objects) executed concurrently on a pool of native threads
> (`Dispatchers.Default`), with safe management via the Boehm GC and thread-safe FIFO synchronization.
> Details: ADR 48 and ADR 51.

Eiwa offers lightweight concurrency, real multi-core parallelism and structured concurrency through stdlib functions: `task { }`, `task(dispatcher) { }` and `.await()`. There are no special keywords or callbacks — just lambdas, dispatchers and generic types.

### 20.1 Basic Concepts

- `task { expr }` — runs a lambda **eagerly** directly on the `Dispatchers.Default` native thread pool and returns a `StackTask<T>`. It does not block the current thread and runs concurrently in the background.
- `task(dispatcher) { expr }` — runs the task on a specific dispatcher (e.g. `Dispatchers.Single` or a custom pool).
- `task.await()` — a method on `StackTask<T>` that suspends the current coroutine until the task's result is available and yields the return value `T`.
- `StackTask<T>` — generic type declared in the stdlib (`src/std/coroutines.ei`), implementing the `Awaitable<T>` contract.

```kotlin
import { Task } from "std.core"

fun fetchUsers(): List<String> {
    return ["Alice", "Bob"]
}

fun fetchConfig(): String {
    return "config-data"
}

init {
    // Launch two tasks in parallel on the Dispatchers.Default threads
    val usersTask = task { fetchUsers() }
    val configTask = task { fetchConfig() }

    // Await both — cooperative/cross-thread suspension without blocking the pipeline
    val users = usersTask.await()
    val config = configTask.await()

    println(users.toString())
    println(config)
}
```

#### Task Return Values and `await` Hoisting in Assignments
The value produced by a `task { ... }` block is defined by its **final expression**:
```kotlin
val t = task {
    sleepMs(10)
    42 // Return expression
}
```

`.await()` calls can be used directly in compound expressions and variable reassignment statements, with no need for manual intermediate temporaries:
```kotlin
var total = 100
total = t.await() + total // Automatic hoisting: total becomes 142
```


### 20.2 Dispatchers and Thread Pools

Eiwa adopts the `Dispatchers` model (Kotlin-style) to control where and how tasks execute:

```kotlin
import { Dispatchers, Threads } from "std.coroutines"

// 1. Dispatchers.Default:
// Sized automatically with N threads = Threads.numCores()
val tDefault = task { 
    // Runs on one of the multi-core pool threads
}

// 2. Dispatchers.Single:
// Runs cooperatively on a single thread
val tSingle = task(Dispatchers.Single) {
    // Runs on the cooperative single-thread queue
}

// 3. Custom Pools:
// Creating dedicated pools to isolate heavy or I/O tasks
val dbPool = Dispatchers.create(name = "db-pool", threads = 4)
val tDb = task(dbPool) {
    // Runs exclusively on the 4-thread pool
}
```

### 20.3 Multiple Tasks in Parallel

Tasks are distributed across the pool threads. The CPU truly executes them in parallel:

```kotlin
init {
    val t1 = task { 10 + 20 }
    val t2 = task { 30 + 40 }

    val r1 = t1.await()
    val r2 = t2.await()

    assert(r1 == 30)
    assert(r2 == 70)
}
```

### 20.4 Nested Tasks

Tasks can contain other tasks. The inner `await()` suspends only the outer task's continuation, freeing the pool worker for other tasks:

```kotlin
init {
    val outer = task {
        val inner = task { 7 * 6 }
        inner.await() + 1
    }

    assert(outer.await() == 43)
}
```

### 20.5 Scope Capture & Atomics

Like plain lambdas, the `task { }` block captures variables from the surrounding lexical scope. Captured mutable variables are promoted to shared cells on the heap:

```kotlin
init {
    val multiplier = 10
    val t = task { multiplier * 5 }
    assert(t.await() == 50)
}
```

### 20.6 Structured Concurrency

Eiwa follows the **structured concurrency** model: the runtime and dispatchers guarantee that scheduled tasks complete in order when the main scope finishes (`main` / tests run an automatic drain).

### 20.7 Concurrency and I/O Objects (`Coroutine` & `EventLoop`)

The top-level forms (`std.system`, implicit, no import) for everyday use:

```kotlin
init {
    sleep(2)     // blocks the current thread for 2 SECONDS (nanosleep)
    sleepMs(500) // blocks the current thread for 500 MILLISECONDS
    yield()      // yields the current thread (sched_yield)

    // park(): parks the current thread FOREVER (0% CPU) —
    // the idiom for keeping main alive until the process is killed:
    // task { ... }
    // task { ... }
    // park()
}
```

The standard library also exposes the object forms in `std.coroutines`
(same blocking semantics outside of `task`):

```kotlin
import { Coroutine, EventLoop } from "std.coroutines"

fun example() {
    Coroutine.yield()
    Coroutine.sleepMs(1)
    Coroutine.sleep(2)         // seconds, like the top-level form
    Coroutine.sleepNanos(2000000000) // nanoseconds (low-level primitive)

    // Wait for socket/FD readiness (poll).
    EventLoop.waitReadable(fd)
    EventLoop.waitWritable(fd)
}
```

> **Inside a `task { }` body**, `sleep`/`sleepMs`/`yield` become real
> cooperative suspension points (state machine): the worker is released to other tasks while the timer
> hasn't fired. `await()` registers the caller on the waiter chain and resumes as soon as the result is ready.
>
> Suspension propagates through ordinary methods: a method that (transitively)
> calls a suspending stdlib operation (`Socket.read`/`write`, `accept`,
> `sleep`, `yield`, `waitReadable`/`waitWritable`) suspends cooperatively
> when called from a task — no annotation needed in user code, the compiler
> infers it. Suspend calls also compose inside expressions, conditions and
> loops (the compiler lifts them automatically), and recursive suspend
> functions are supported.
>
> Calls through a `contract`-typed value resolve to the single known
> implementor transparently. With zero or several implementors the call
> stays blocking: a warning is issued for captured values, while a
> contract-typed task-local is a compile-time error (use a concrete type).
>
> **`park()` never suspends** — not even inside `task`. Use it only in `main` (or on dedicated
> threads) to park the process; inside a task, prefer `sleep`/`await`.

### 20.8 Synchronization & Atomicity Primitives (`sync`, `Mutex`, `AtomicInt`)

For safe synchronization and communication between multiple parallel threads and concurrent coroutines, the standard library offers high-level support via `sync` (`std.thread`) and lock-free atomic operations (`std.atomic`):

#### 1. `sync { ... }` and `sync(lock) { ... }` (Idiomatic Synchronization)
Guarantees mutual exclusion in code blocks with clean lambda syntax. You can use the default global lock or dedicated `Mutex()` instances:

```kotlin
import { sync, Mutex } from "std.thread"

var globalCounter = 0
val userLock = Mutex()

// Synchronization using the default global lock:
sync {
    globalCounter = globalCounter + 1
}

// Synchronization with a dedicated lock for independent resources:
sync(userLock) {
    // critical section isolated to userLock only
}

// Or via the direct withLock method:
userLock.withLock {
    // critical section
}
```

#### 2. `AtomicInt` & `AtomicBool` (Lock-Free Atomic Operations)
For simple counters and flags, atomic operations at the hardware-instruction level are faster than locks:

```kotlin
import { AtomicInt, AtomicBool } from "std.atomic"

val counter = AtomicInt.create(0)
counter.incrementAndGet()  // Atomically increments
counter.addAndGet(10)       // Atomic add
val current = counter.get() // Thread-safe read

val flag = AtomicBool.create(false)
flag.set(true)
```

#### 4. `Threads` (Low-Level Natives)
Besides lightweight coroutines (`task`), you can spawn native OS threads directly:

```kotlin
import { Threads } from "std.thread"

val cores = Threads.numCores() // Number of CPU cores

// Fire-and-forget: the thread detaches itself and the OS reclaims
// its stack as soon as the block finishes. Use for listeners, watchdogs
// and one-shot jobs.
Threads.spawn {
    // Runs on an isolated native pthread
}

// Joinable: returns the handle and requires `join()`. Until someone joins,
// the thread's stack (8 MiB default) stays reserved.
val thread = Threads.spawnJoinable {
    // Work whose completion you need to wait for
}
thread.join() // Waits for the thread to finish

// Custom stack: default 8 MiB (Linux default, fits deepStep 200000;
// 2-4 MiB overflow). For deeper recursion, request 16 MiB. Custom
// dispatchers use Dispatchers.createWithStack(name, threads, stackSize).
val big = Threads.spawnJoinableWithStack({
    // deep recursion
}, 16777216)
big.join()
```

---

## 21. Serialization (JSON & YAML)

Eiwa offers compile-time serialization without runtime reflection (ADR 27). You opt in by implementing the `Serializable` contract, then compose format skills (`+ Json`, `+ Yaml`) to add `toJson()`/`toYaml()` methods.

### 21.1 Basic Usage

```kotlin
import { Json } from "std.json"
import { Yaml } from "std.yaml"

type User(val name: String, val age: Int) : Serializable + Json + Yaml

init {
    val u = User("Ana", 30)
    print(u.toJson())   // {"name": "Ana", "age": 30}
    print(u.toYaml())   // name: "Ana"\nage: 30
}
```

### 21.2 Nested Objects

Any field whose type also implements `Serializable` is wrapped and serialized recursively.

```kotlin
import { Json } from "std.json"

type Address(val city: String) : Serializable + Json
type Person(val name: String, val addr: Address) : Serializable + Json

init {
    val p = Person("Bob", Address("SP"))
    print(p.toJson())
    // {"name": "Bob", "addr": {"city": "SP"}}
}
```

### 21.3 Fields with Lists

`List<T>` fields where `T` is serializable are serialized as JSON arrays / YAML sequences.

```kotlin
import { Json } from "std.json"

type Team(val name: String, val members: List<String>) : Serializable + Json

init {
    val t = Team("A-Team", ["Alice", "Bob"])
    print(t.toJson())
    // {"name": "A-Team", "members": ["Alice", "Bob"]}
}
```

### 21.4 Fields Are Filtered

Only serializable types (primitives, `: Serializable` types, and `List<T>` of these) appear in the output. Other fields are silently skipped — no annotations needed.

```kotlin
import { Json } from "std.json"

type NotSerializable(val x: Int)
type WithIgnored(val label: String, val ignored: NotSerializable) : Serializable + Json

init {
    val w = WithIgnored("visible", NotSerializable(42))
    print(w.toJson())
    // {"label": "visible"}    -- ignored field is absent
}
```

### 21.5 Renaming Fields with `@Alias`

Primary-constructor properties accept the `@Alias("wire_name")` annotation (the same one used for FFI function mapping) to decouple the Eiwa field name from the serialized name. The alias is honored by **both directions** — it becomes the `SerdeField` name on serialize and the lookup key on deserialize — and is **format-agnostic**, because it lives at the `SerdeValue` layer, not in any specific encoder.

```kotlin
import { Json, fromJson } from "std.json"

type PersonaDto(
    val id: String,
    @Alias("avatar_url") val avatarUrl: String,
    @Alias("created_at") val createdAt: String
) : Serializable + Json

init {
    val p = PersonaDto("p-1", "http://img/a.png", "2026-01-01")
    print(p.toJson())
    // {"id": "p-1", "avatar_url": "http://img/a.png", "created_at": "2026-01-01"}

    val back = fromJson<PersonaDto>(p.toJson())
    print(back.avatarUrl)  // http://img/a.png
}
```

The same type works unchanged with `+ Yaml` or any other format skill — `toYaml()` emits `avatar_url:` too.

### 21.6 Custom `serdeFields()`

You can override `serdeFields()` manually to rename, reorder, or omit fields — no annotation system needed.

```kotlin
import { Json } from "std.json"

type User(val fullName: String, val age: Int) : Serializable + Json {
    implement fun serdeFields(): List<SerdeField> = [
        SerdeField("name", SerdeString(fullName)),
        SerdeField("age", SerdeInt(age)),
    ]
}
```

### 21.7 Adding a New Format

New formats (Toml, XML, binary) are skills written in pure Eiwa — zero compiler changes.

```kotlin
skill Toml : Serializable {
    fun toToml(): String = writeToml(this.serdeFields())
}

// Then use: type Config : Serializable + Toml
```

### 21.8 Deserialization (`fromJson` / `fromYaml`)

Decoding mirrors encoding through the same `SerdeValue` layer, so it is
format-agnostic: `fromJson<T>(raw)` and `fromYaml<T>(raw)` share the
compiler-generated `deserialize` companion. Rules:

- A missing key for a required (non-nullable, no-default) field throws
  `Exception("Missing required field 'x' for type 'T'")` instead of decoding
  a silent zero value. Fields with declared defaults apply the default; absent
  or explicit-`null` nullable fields decode as `null`.
- `Map<String, V>` fields (with serializable `V`) and nested `List<T>`
  decode element-wise, including round-trips (`fromJson(serializeJson(x))`).

### 21.9 Closed Unions (externally-tagged dispatch)

A `union` (§11.10) decodes by dispatching on its single wrapper key
(`{"goto": {...}}` → `Goto.deserialize(inner)`); unknown tags and
cardinality violations (0 or 2+ keys) throw `Exception` with detail instead
of decoding `null`. `List<Step>`, `Map<String, Step>` and direct `Step`
fields all dispatch element-wise, so a whole pipeline round-trips:

```kotlin
import { fromJson, serializeJsonValue } from "std.json"

type Pipeline(val name: String, val steps: List<Step>, val required: List<String>) : Serializable

val pipe = fromJson<Pipeline>(raw)
val back = fromJson<Pipeline>(serializeJsonValue(pipe.serialize()))
assert(back.steps.size() == pipe.steps.size())
```

### 21.10 Limitations (v1)

- **Boxing overhead** — each field is boxed into `SerdeInt`/`SerdeString`/etc. at the point of `serdeFields()` construction. This is a one-time cost per call; the encoders themselves are pure function calls that walk the list with contract dispatch.
- **Unions:** no inline payloads (`union Step { Goto(url: String) }`), no generics, no `fromJson<List<Step>>` at top level; union values don't implement `Serializable` as a contract (serialize via `s.serialize()`).

---

## 22. Standard Library Logging (`std.log`)

Eiwa includes a native, structured logging package in `std.log` featuring lazy message evaluation, custom formatters, contextual key-value logging, and `Throwable` exception support.

### 22.1 Basic Facade (`Log`)

The global `Log` object provides standard logging functions across all log levels:

```kotlin
import { Log, LogLevel } from "std.log"

init {
    Log.info { "Application started" }
    Log.debug { "Debug info" }
    Log.warn { "Warning message" }
}
```

### 22.2 Log Levels (`LogLevel` Enum)

Log levels are defined using the native `LogLevel` enum:

- `LogLevel.TRACE` (ordinal 0)
- `LogLevel.DEBUG` (ordinal 1)
- `LogLevel.INFO` (ordinal 2)
- `LogLevel.WARN` (ordinal 3)
- `LogLevel.ERROR` (ordinal 4)
- `LogLevel.OFF` (ordinal 5)

You can set the minimum log level globally or on individual `Logger` instances:

```kotlin
Log.setLevel(LogLevel.WARN)
Log.info { "This will NOT be printed" }
Log.warn { "This WILL be printed" }
```

### 22.3 Lazy Evaluation via Lambdas

All log functions accept a message closure (`() -> String`) instead of a raw string. If a log level is filtered out by the logger, **the closure is never executed**, eliminating string allocation and formatting overhead when logging is disabled:

```kotlin
Log.setLevel(LogLevel.INFO)
Log.trace { 
    // Heavy string calculation - NEVER executed when log level is INFO!
    "Complex calculation: " + heavyComputation().toString() 
}
```

### 22.4 Throwable Exception Logging

Pass a `Throwable` exception as the first argument to `warn` or `error` to include exception details:

```kotlin
try {
    throw Exception("Connection failed")
} catch (e: Throwable) {
    Log.error(e) { "Failed to connect to server" }
}
```

### 22.5 Contextual Key-Value Logging (`with`)

Create child loggers enriched with contextual fields using `Log.with(key, value)` or `Log.withFields(map)`:

```kotlin
val reqLogger = Log.with("req_id", "abc-123").with("user", "alice")
reqLogger.info { "Processing request" }
// Output: [2026-07-22 22:00:00] [INFO] Processing request {req_id=abc-123, user=alice}
```

### 22.6 Log Formatters (`TextFormatter` and `JsonFormatter`)

The library includes two built-in formatters:
- `StandardLogFormatter` (using `TextFormatter` skill): Human-readable terminal output with ANSI colors.
- `JsonLogFormatter` (using `JsonFormatter` skill): Single-line structured JSON logs for log aggregators (Elasticsearch, Datadog).

```kotlin
import { Log, JsonLogFormatter } from "std.log"

init {
    Log.setFormatter(JsonLogFormatter())
    Log.info { "User logged in" }
    // Output: {"timestamp":"2026-07-22 22:00:00","level":"INFO","message":"User logged in"}
}
```

---

## 23. Generics & Monomorphization

Eiwa supports generic functions, methods, and types using a **monomorphization** strategy: for every unique combination of concrete type arguments, the compiler generates a dedicated copy of the function or type (like C++ templates and Rust generics). This gives zero-cost abstraction — no boxing, no vtable dispatch for monomorphized calls.

### 23.1 Generic Function Declarations

Generic parameters are declared with `<T>` after the function name:

```kotlin
fun identity<T>(x: T): T {
    return x
}

init {
    assert(identity(42) == 42)           // inferred: identity<Int>
    assert(identity("hello") == "hello") // inferred: identity<String>
}
```

Multiple type parameters are comma-separated:

```kotlin
fun pair<A, B>(a: A, b: B): Pair<A, B> {
    return Pair(a, b)
}
```

### 23.2 Explicit Type Arguments

You can specify type arguments explicitly with `<Type>` immediately after the function name (before the argument parentheses):

```kotlin
init {
    val x = identity<Int>(42)
    val y = identity<String>("hello")
    val z = identity<String | Int>(42) // union type parameter
}
```

### 23.3 Generic Methods on Types

Methods on `type` declarations can also have their own generic parameters:

```kotlin
type Util {
    fun wrap<T>(value: T): Pair<String, T> {
        return Pair("wrapped", value)
    }
}

init {
    val util = Util()

    // Explicit type args
    val p1 = util.wrap<Int>(42)
    assert(p1.first == "wrapped")
    assert(p1.second == 42)

    // Inferred type args (from argument type)
    val p2 = util.wrap("hello")
    assert(p2.first == "wrapped")
    assert(p2.second == "hello")
}
```

### 23.4 Generic Types (`type Task<T>`)

Types can declare generic parameters, and the monomorphizer generates a dedicated C struct per concrete instantiation:

```kotlin
type Box<T>(val value: T)

init {
    val intBox = Box(42)     // type: Box<Int>
    val strBox = Box("eiwa") // type: Box<String>

    assert(intBox.value == 42)
    assert(strBox.value == "eiwa")
}
```
---

## 24. Scope Functions (`let`, `run`, `also`, `apply`, `takeIf`, `takeUnless`, `with`)

Kotlin-style scope functions are available on **every type** — primitives included — via the auto-injected `Scope<T>` skill from `std.core` (ADR 40). The lambda receives the receiver as the implicit `it` parameter.

### 24.1 `let` — Transform a Value

`let` returns the lambda's result:

```kotlin
val doubled = 5.let { it * 2 }        // 10
val name = person.let { it.name }     // extracts a property
val chained = 5.let { it * 2 }.let { it + 1 }  // 11
```

### 24.2 `run` — Execute and Return

`run` behaves like `let` (returns the lambda result); use it for grouping operations:

```kotlin
val greeting = person.run { it.name + "!" }
```

### 24.3 `also` / `apply` — Side Effects, Return the Receiver

Both return the receiver itself, useful for configuration or mutation chains. Note that a lambda whose last statement is an assignment returns the assigned value, so end the lambda with a `Void` expression (e.g. `println`) when the expected type is `(T) -> Void`:

```kotlin
val p = Person("Leo", 30).also {
    it.age = it.age + 1
    println(it.age.toString())   // last expression is Void
}
// p.age == 31

val q = person.apply {
    it.name = "Ana"
    println(it.name)
}
```

### 24.4 `takeIf` / `takeUnless` — Nullable Filtering

Returns the receiver (`T?`) when the predicate holds (`takeIf`) or fails (`takeUnless`), otherwise `null`:

```kotlin
val adult = person.takeIf { it.age > 18 }       // Person | Null
val kid   = person.takeUnless { it.age > 18 }   // Person | Null

if (adult != null) {
    println(adult!!.name)
}
```

### 24.5 `with` — Top-Level Function

Unlike the others, `with` is a top-level generic function (not a method):

```kotlin
val summary = with(person) { it.name + " is " + it.age.toString() }
val answer  = with(20) { it + 22 }   // 42
```

### 24.6 Name Conflicts

If a type declares its own `let`, `run`, etc., the type's explicit method wins; the scope function remains available qualified as `Scope_let`, `Scope_run`, etc. (same rule as `toString` vs `Stringable` — see 11.6).

---

## 25. Database Contracts & Connection Pooling (`std.db`)

Eiwa provides provider-independent database contracts in `std.db` alongside a generic, cooperative connection pool (`ConnectionPool<C>`). Application code should depend only on `std.db` contracts (`Connection`, `Statement`, `Result`, `Row`) rather than driver-specific implementations.

### 25.1 Core Database Contracts

* **`Row`**: Extracted query row with type-safe accessors (`.int("col")`, `.string("col")`, `.bool("col")`, `.isNull("col")`).
* **`Result`**: Result of a query (`.rows()`) or DDL/DML statement (`.rowsAffected()`).
* **`Statement`**: Prepared statement interface (`.query()`, `.execute()`).
* **`Connection`**: Core database connection interface (`.query(sql, params)`, `.execute(sql, params)`, `.prepare(sql)`, `.close()`).

### 25.2 Generic Cooperative Connection Pool (`ConnectionPool<C>`)

The `ConnectionPool<C>` type is generic over any connection type `C` implementing `Connection` and `Closeable`. It manages connections non-blockingly by yielding the current coroutine via `Coroutine.yield()` when the pool reaches its maximum connection limit.

```kotlin
import { ConnectionPool, Connection } from "std.db"
import { Postgres } from "std.postgres"

init {
    // Instantiate a Postgres pool with a max of 10 connections
    val pool = Postgres.pool("postgres://user:pass@localhost/mydb", maxConnections = 10)

    // Execute queries transparently through the pool
    val res = pool.query("SELECT * FROM users WHERE id = $1", ["1"])
    for (res.rows()) { row ->
        print(row.string("name"))
    }

    // Execute transactions safely
    pool.transaction { conn ->
        conn.execute("INSERT INTO audit_logs (action) VALUES ($1)", ["LOGIN"])
    }

    // Fluent Parameter Binding via BoundStatement
    pool.prepare("INSERT INTO users (name, age) VALUES ($1, $2)")
        .bind("Ana")
        .bind(25)
        .execute()

    pool.close()
}
```

---

## 26. Unique Identifiers (`std.uuid` & `std.ulid`)

Eiwa provides built-in support for 128-bit unique identifiers through the standard packages `std.uuid` and `std.ulid`.

### 26.1 `std.uuid` — UUID v7 (Time-Ordered) & UUID v4 (Random)

`Uuid` is an immutable 128-bit structure representing a Universally Unique Identifier.

* **UUID v7 (Default / Recommended)**: Combines a 48-bit Unix millisecond timestamp with 74 bits of CSPRNG entropy. Time-ordered, ideal for database primary keys (index-friendly).
* **UUID v4**: Fully random CSPRNG UUID.
* **RFC String Format**: Standard 36-character format (`8-4-4-4-12` hex characters with hyphens).

```kotlin
import { Uuid, Identifier } from "std.uuid"

init {
    // Generate UUID v7 (time-ordered, default)
    val id7 = Uuid.generate() // or Uuid.v7()
    println(id7.toString())   // e.g. "018f6c52-7b2a-7123-8abc-123456789abc"
    assert(id7.version() == 7)

    // Generate UUID v4 (random)
    val id4 = Uuid.v4()
    println(id4.toString())   // e.g. "f47ac10b-58cc-4372-a567-0e02b2c3d479"
    assert(id4.version() == 4)

    // Parse existing UUID string (returns null if invalid)
    val parsed = Uuid.parse("018f6c52-7b2a-7123-8abc-123456789abc")
    if (parsed != null) {
        assert(parsed == id7)
    }

    // Contract polymorphism
    val genericId: Identifier = Uuid.generate()
    println(genericId.toString())
}
```

### 26.2 `std.ulid` — ULID (Universally Unique Lexicographically Sortable Identifier)

`Ulid` is a 128-bit identifier encoded as a 26-character Crockford Base32 string (`0123456789ABCDEFGHJKMNPQRSTVWXYZ`).

* **Structure**: 48-bit Unix millisecond timestamp (10 chars) + 80 bits of CSPRNG entropy (16 chars).
* **Sortable**: Lexicographically sortable across systems.
* **Timestamp Extraction**: Direct access to the embedded 48-bit Unix millisecond timestamp.

```kotlin
import { Ulid } from "std.ulid"

init {
    // Generate ULID
    val ulid = Ulid.generate()
    println(ulid.toString()) // e.g. "01KYR9VPX561EXNHG95R8REG8R" (26 chars)

    // Access embedded timestamp in milliseconds
    val ts = ulid.timestamp()
    println("Created at millis: " + ts.toString())

    // Parse Crockford Base32 ULID string (returns null if invalid)
    val parsed = Ulid.parse("01KYR9VPX561EXNHG95R8REG8R")
    if (parsed != null) {
        assert(parsed == ulid)
    }
}
```

---

## 27. Random Number Generation (`std.random`)

Eiwa provides random generation functionality via `std.random`, which offers both system entropy (`Random`) and deterministic seedable generation (`SeededRandom`).

### 27.1 System Random (`Random`)

* **`nextInt(min, max)`**: Returns a random integer in the range `[min, max]`.
* **`nextDouble()`**: Returns a random `Double` in the range `[0.0, 1.0)`.
* **`nextDouble(min, max)`**: Returns a random `Double` in the range `[min, max)`.
* **`nextPercent()`**: Returns a random integer between `0` and `100`.
* **`nextBool()`**: Returns a random boolean.
* **`choice(list)`**: Returns a random element from a list (or `null` if empty).
* **`shuffle(list)`**: Returns a new list with elements randomly permuted.

```kotlin
import { Random } from "std.random"

init {
    val roll = Random.nextInt(1, 6)
    val pct = Random.nextPercent()
    val d = Random.nextDouble() // Double between 0.0 and 1.0
    val dRange = Random.nextDouble(10.5, 20.5) // Double between 10.5 and 20.5
    
    val items = ["apple", "banana", "cherry"]
    val picked = Random.choice(items) // String?
    
    val numbers = [1, 2, 3, 4, 5]
    val shuffled = Random.shuffle(numbers) // List<Int>
}
```

### 27.2 Seeded Random (`SeededRandom`)

`SeededRandom` is a deterministic Linear Congruential Generator (LCG) useful for games, simulations, and reproducible testing.

```kotlin
import { SeededRandom, Random } from "std.random"

init {
    // Create seeded generator directly or via Random.seeded(seed)
    val rng = SeededRandom(12345)
    // or: val rng = Random.seeded(12345)

    val n1 = rng.nextInt(1, 100)
    val n2 = rng.nextInt(1, 100)
}
```

---

## 28. Primitive Numerical Types (`Int` & `Double`) and Standard Math (`std.math`)

Eiwa provides two core primitive numerical types for high-performance systems programming and numerical computation: `Int` and `Double`.

### 28.1 The `Int` Type (64-bit Signed Integer)

`Int` represents a 64-bit signed integer (mapped directly to LLVM `i64`).

* **Literals**: `42`, `-10`, `0`.
* **Arithmetic**: Supports `+`, `-`, `*`, `/` and `%` (remainder, truncated sign — `17 % 5 == 2`, `(-17) % 5 == -2`). Custom types overload `%` via `operator fun rem`.
* **Bitwise**: Supports `&` (and), `|` (or), `^` (xor), `~` (unary not), `<<` (shift left) and `>>` (arithmetic shift right, sign-preserving) on `Int` only — mixing `Double` is a `TypeError`. Shift counts are masked to 6 bits (`& 63`), so `1 << 64 == 1`. Precedence, tightest first: unary `~`, `* / %`, `+ -`, `as`/`is`, `<< >>`, `&`, `^`, `|`, comparisons, equality, `&&`, `||`.
* **Conversions**:
  * `.toDouble()`: Converts `Int` to a 64-bit `Double`.
  * `.toInt()`: Returns `this` (`Int`).
  * `.toString()`: Converts the integer to its string representation.
* **Contracts**: Implements `Stringable`, `Equatable`, and `Hashable`.

```kotlin
val a: Int = 42
val d: Double = a.toDouble() // 42.0
val s: String = a.toString() // "42"
```

### 28.2 The `Double` Type (64-bit IEEE 754 Floating Point)

`Double` represents a 64-bit IEEE 754 double precision floating point number (mapped directly to LLVM `double`).

* **Literals**: Decimal numbers such as `3.14159`, `0.0`, `-15.5`, `123.456`.
* **Arithmetic & Comparisons**: Supports `+`, `-`, `*`, `/`, `%`, `<`, `>`, `<=`, `>=`, `==`, `!=`.
* **Automatic Promotion**: Mixing `Int` and `Double` in binary arithmetic (`+`, `-`, `*`, `/`) automatically promotes the operation and result to `Double`.
* **Conversions**:
  * `.toInt()`: Truncates and converts `Double` to 64-bit `Int`.
  * `.toDouble()`: Returns `this` (`Double`).
  * `.toString()`: Formats the floating point number as a string.
* **String Conversion**: `String` provides `.toDouble()` (via `Standard.atof`) to parse numbers from strings.
* **Contracts**: Implements `Stringable`, `Equatable`, and `Hashable`.

```kotlin
val pi: Double = 3.14159
val radius: Double = 2.5

// Mixed Int and Double arithmetic (promotes to Double)
val area = pi * radius * radius // 19.6349375...

// Conversions
val roundedInt: Int = area.toInt() // 19
val parsedDouble: Double = "12.34".toDouble() // 12.34
```

### 28.3 Standard Math Library (`std.math`)

The `std.math` package provides mathematical functions and utilities. Floating point math functions are bound natively to `<math.h>` double precision routines via the `Math` object.

```kotlin
import { Math, mod } from "std.math"

init {
    // Trigonometry
    val s = Math.sin(1.570796) // ~1.0
    val c = Math.cos(0.0)      // 1.0
    val t = Math.tan(0.785398) // ~1.0

    // Roots & Powers
    val root = Math.sqrt(16.0)     // 4.0
    val power = Math.pow(2.0, 3.0) // 8.0

    // Rounding & Absolute Value
    val absVal = Math.abs(-15.5) // 15.5
    val fl = Math.floor(4.9)     // 4.0
    val cl = Math.ceil(4.1)      // 5.0
    val rd = Math.round(4.6)     // 5.0

    // Integer Modulo Helper
    val remainder = mod(10, 3) // 1
}
```

#### Summary of `Math` Methods

| Method | Signature | Description |
| :--- | :--- | :--- |
| `Math.sin(x)` | `(Double) -> Double` | Returns the sine of $x$ (in radians). |
| `Math.cos(x)` | `(Double) -> Double` | Returns the cosine of $x$ (in radians). |
| `Math.tan(x)` | `(Double) -> Double` | Returns the tangent of $x$ (in radians). |
| `Math.sqrt(x)` | `(Double) -> Double` | Returns the square root of $x$. |
| `Math.pow(base, exp)` | `(Double, Double) -> Double` | Returns $base^{exp}$. |
| `Math.abs(x)` | `(Double) -> Double` | Returns the absolute value of $x$. |
| `Math.floor(x)` | `(Double) -> Double` | Returns the largest integer $\le x$. |
| `Math.ceil(x)` | `(Double) -> Double` | Returns the smallest integer $\ge x$. |
| `Math.round(x)` | `(Double) -> Double` | Returns $x$ rounded to the nearest integer. |
| `mod(a, b)` | `(Int, Int) -> Int` | Returns the integer remainder of $a / b$. |

---

## 29. Money & Financial Calculations (`std.money`)

Eiwa provides built-in support for exact financial calculations through the standard package `std.money`, based on Martin Fowler's Money Pattern and minor unit integer representation.

### 29.1 Standard Currencies & Money Type

`Money` encapsulates an integer amount of minor units (`cents: Int`) and a `Currency` instance (`code`, `name`, `symbol`, `decimals`, `decimalSeparator`, `thousandSeparator`). This guarantees zero floating point rounding errors.

```kotlin
import { brl, usd, eur, jpy, Currencies, Money, Currency } from "std.money"

init {
    val m1 = brl(1050) // R$ 10,50 (1050 cents)
    val m2 = usd(2500) // $ 25.00 (2500 cents)
    val m3 = jpy(1000) // ¥ 1000 (0 decimal sub-units)

    println(m1.format()) // "R$ 10,50"
    println(m2.format()) // "$ 25.00"
    println(m3.format()) // "¥ 1,000"
}
```

### 29.2 Mathematical Operators & Currency Safety

Mathematical operations (`+`, `-`, `*`, `==`) are overloaded on `Money`. Addition and subtraction enforce strict currency matching and throw an exception if currencies differ.

```kotlin
val a = brl(1500)
val b = brl(500)

val sum = a + b    // R$ 20.00
val diff = a - b   // R$ 10.00
val mult = b * 3   // R$ 15.00
assert(sum == brl(2000))
```

### 29.3 Fowler Allocation Engine (`allocate` & `split`)

Splitting money across installments or percentages avoids fractional cent loss by allocating remainder cents 1-by-1 to the first buckets.

```kotlin
val tenReais = brl(1000) // R$ 10.00

// Split equally into 3 parts: R$ 3.34, R$ 3.33, R$ 3.33
val parts = tenReais.split(3)
assert(parts[0].cents == 334)
assert(parts[1].cents == 333)
assert(parts[2].cents == 333)
assert(parts[0] + parts[1] + parts[2] == tenReais) // Exact sum preserved!

// Weighted allocation (70% and 30%)
val allocated = tenReais.allocate([7, 3])
assert(allocated[0].cents == 700)
assert(allocated[1].cents == 300)
```


```

---

## 30. Developer CLI (`eiwa`)

`eiwa` is the official developer CLI (project and dependency management). It is written in Eiwa itself (`cli/`) and drives the `eiwac` compiler backend. See `docs/plan_package_manager.md` for the full specification.

```bash
eiwa <command> [project-dir|file.ei] [options]

Commands (implemented):
  init         Create a new project (eiwa init [dir])
  add          Add a dependency (eiwa add <name> <source> [--branch|--tag|--commit <ref>] | --path <dir>)
  remove       Remove a dependency (eiwa remove <name>)
  build        Compile the project (src/main.ei) to a native binary
  run          Compile and execute the project
  test         Run all test blocks (*_test.ei) found in the project
  freeze       Pin resolved dependency commits into eiwa.freeze
  update       Re-resolve dependencies (or one: eiwa update <name>)
  -h, --help   Show help

Arguments:
  project-dir  Project directory (default: current directory)
  file.ei      Standalone Eiwa source file (delegated to eiwac)

Options:
  -o <name>       Output binary name/path (build)
  --backend=<b>   Backend for delegated files (c | llvm)
  --release       Optimized build (delegated files)
  --frozen        Fail if eiwa.freeze does not exist (for CI)
```

### 30.1 Standalone Files (Delegation to `eiwac`)

`eiwa run` and `eiwa build` also accept a standalone `.ei` file. When any argument after the command ends with `.ei` (and there is no `eiwa.yaml`), the CLI skips project mode entirely and forwards the full command line to the `eiwac` backend (no `eiwa.yaml` required). `eiwa test <file.ei>` inside a project instead runs through the project flow, so the file still sees the project's dependencies:

```bash
eiwa run app.ei                  # compile + execute (standalone .ei, JIT)
eiwa build app.ei -o my_tool     # native binary
eiwa test app_test.ei            # run test "name" {} blocks in the file
eiwa run app.ei -- arg1 arg2     # forward args to the program after `--`
```

> **`run` modes:** a standalone `file.ei` is executed through the in-process
> LLVM JIT; a **project** (`src/main.ei`) is compiled to a cached native
> binary and executed (see 30.7), which is what makes warm project `run`s
> ~0.05-0.1s.

Flags (`--release`, `--backend=llvm`, ...) and key-value options (`-o`, `--module-path`, ...) can appear before or after the file — they are forwarded verbatim. Project commands (`init`, `add`, `remove`, `freeze`, `update`) and `run`/`build`/`test` on a directory still use the project flow.

The same flags work in **project mode**: `eiwa build --release`, `eiwa run --backend=llvm`, extra `--module-path` entries and program args after `--` (`eiwa run -- arg1 arg2`) are forwarded to the `eiwac` invocation. `-o` overrides the `output:` manifest field on `build`.

### 30.2 Project Layout & Manifest

A project is a directory with an `eiwa.yaml` manifest and a fixed `src/main.ei` entry point. `eiwa init [dir]` scaffolds it (manifest, `src/main.ei` hello world and `test/`):

```text
my-project/
├── src/
│   └── main.ei
├── test/
└── eiwa.yaml
```

```yaml
name: my-project
version: 1.0.0
output: bin/my-tool   # optional, default: bin/<name>

dependencies:
  html:
    github: eiwa-lang/html
    branch: main
```

### 30.3 Git Dependencies

Dependencies come exclusively from git hosts — there is no central registry. Sources: `github:` and `gitlab:` (`org/repo` shorthand) or `git:` (any git URL), each with optional `branch`, `tag`, or `commit` (default: HEAD of the default branch).

Dependencies are resolved with `git ls-remote`, cloned once into the shared local repository `~/.eiwa/repository/<name>/<commit>`, and passed to `eiwac` as `--module-path <repo>/src`. `eiwa build` never upgrades dependencies by itself — only `eiwa update` re-resolves refs.

```bash
eiwa add orm github:eiwa-lang/orm --branch main
eiwa add pg gitlab:eiwa-lang/postgres --tag v1.0.0
eiwa add util https://git.example.com/util.git --commit 84d2ab3
eiwa remove orm
```

```kotlin
// src/main.ei
import { html } from "html"
```

### 30.4 Freeze & Reproducible Builds

The first resolution is recorded in `~/.eiwa/resolutions/<manifest-hash>.yaml` and reused without network access. `eiwa freeze` writes `eiwa.freeze` with every dependency pinned to its exact resolved commit (`branch`/`tag` are replaced by `commit`). If `eiwa.freeze` exists, it overrides the local resolution; commit it for reproducible builds. `eiwa build --frozen` fails when no freeze file exists (intended for CI). `eiwa update [name]` re-resolves from `eiwa.yaml` and refreshes both the resolution cache and the freeze file.

```yaml
# eiwa.freeze
dependencies:
  html:
    github: eiwa-lang/html
    commit: 84d2ab3
```

### 30.4.1 Local Dependencies (`path:`)

Alongside git dependencies, `eiwa.yaml` accepts **local path dependencies** (ADR 61) — a directory on disk used directly, without cloning, resolution or versioning. This mirrors Cargo `path` / npm `link:` and is ideal for workspace/monorepo development or iterating on a local library.

```yaml
name: my-project
version: 1.0.0

dependencies:
  meulib:
    path: ../meulib
```

Semantics:
- **Points at the directory:** no clone, no `~/.eiwa/repository`, no resolution cache — changes to the directory are reflected on the very next `run`/`build`/`test`.
- **Module convention:** modules are resolved from `<path>/src` (same convention as git deps), passed to `eiwac` as `--module-path <path>/src`.
- **Independent of git:** a `path:` dep coexists with git deps in the same manifest; it is not an "override" of an existing git dep.
- **Dev/build scope only:** `path:` deps do **not** participate in `eiwa freeze` or `eiwa update` — they are always "current".

Add one from the CLI:

```bash
eiwa add meulib --path ../meulib
eiwa add meulib path:../meulib
```

```kotlin
// src/main.ei
import { hello } from "meulib"
```

### 30.5 Compiler Location

The CLI locates `eiwac` in this order:

1. `EIWAC` environment variable
2. An `eiwac` binary next to the `eiwa` executable
3. `eiwac` on `PATH`

### 30.6 Not Yet Implemented

Transitive dependency resolution (MVS). The manifest parser is currently a minimal indentation parser (marked with a TODO in the code) to be replaced by a typed DTO.

### 30.7 Incremental Build Cache (Go-like `run`/`build`)

Eiwa caches compilation artifacts so **unchanged runs/builds cost ~0.01s** and
changing only your own project code costs ~0.25-0.3s — the same feel as `go run`.
See `docs/perf-plan-incremental-cache.md` for the full architecture (ADR 58).

**How it works (two-tier cache):**

| Cache | Location | Keyed by | Hit result |
|-------|----------|----------|------------|
| Full-program binary | `~/.eiwa/cache/bin/<sha256>` | all module sources + compiler + flags | copies binary, skips compiler backend |
| Deps object | `~/.eiwa/cache/objects/<sha256>.o` | deps/std sources + compiler + flags + monomorphization-pool signature | links cached deps `.o` against a freshly emitted entry `.o` |

The compiler emits the program as **two LLVM objects**: the *deps unit*
(std + git dependencies) once — cached — and the *entry unit* (your project
code) on every build, linked together. `eiwa run` on a project compiles
if-stale and executes the native binary directly (no JIT).

```bash
eiwa run       # 1st time (cold): ~0.7-1s · unchanged: ~0.05-0.1s to exec
eiwa build     # 1st time (cold): ~0.7-1s · unchanged: ~0.01s · changed entry: ~0.3s
```

**Environment & flags:**

- `EIWA_CACHE_DIR=/path` — override the cache root (default `~/.eiwa`).
- `--no-cache` — disable the cache entirely (legacy single-module emission).
- `eiwac` itself is built in **ReleaseSafe** by default (`zig build`); pass
  `-Doptimize=Debug` only when developing the compiler.

Caches are **content-addressed and safe**: any change to sources, the compiler
binary, target triple, codegen flags, or the set of instantiated generic types
invalidates the relevant entry automatically. Clearing `~/.eiwa/cache` is
always safe (nothing more than a speed hit).

### 30.8 Docker (`eiwac/eiwa` image)

The repo ships a toolchain image (`Dockerfile`): `eiwac` + `eiwa` CLI + stdlib
on `debian:trixie-slim`, published as `eiwac/eiwa:latest` plus one tag per
release by `.github/workflows/release.yml`. It downloads the release tarball
`eiwa-<version>-linux-<arch>.tar.gz`, sets `EIWA_HOME=/opt/eiwa/src`,
`EIWA_BASELINE_CPU=1`, `WORKDIR /work` and `ENTRYPOINT eiwa`.

> **Tag policy:** `latest` is for local development only. For production builds,
> pin the exact version — check
> `https://github.com/eiwa-lang/eiwa/releases` for the newest tag.

```bash
docker pull eiwac/eiwa:latest   # dev loop

# Run a project (mount it on /work)
docker run --rm -v "$PWD":/work -p 8080:8080 eiwac/eiwa:latest run .

# Run / build a standalone file (delegates to eiwac, no eiwa.yaml needed)
docker run --rm -v "$PWD":/work eiwac/eiwa:latest eiwac run script.ei
```

To ship a service, use a multi-stage build: compile with `eiwac/eiwa`, copy only
the native binary into a slim runtime. Canonical example:
`example/home/Dockerfile` (`eiwa build --release`, then `debian:stable-slim`
with `libcurl4`, `libgc1`, `ca-certificates`):

```dockerfile
FROM eiwac/eiwa:latest AS compile   # prod: pin the exact version, never latest
WORKDIR /app
COPY ./ ./
RUN eiwa build --release

FROM debian:stable-slim AS runtime
RUN apt-get update && apt-get install -y --no-install-recommends \
      libcurl4 libgc1 ca-certificates openssl \
    && rm -rf /var/lib/apt/lists/*
COPY --from=compile /app/app /app/server
WORKDIR /app
CMD ["./server"]
```

```bash
docker build -t my-service .
docker run --rm -p 8080:8080 my-service
```

Notes: commit `eiwa.freeze` and add `--frozen` to the in-image build for
reproducible CI builds; read the listen port from the environment (`PORT`);
the deployed example (`example/home/k8s/02-eiwa.yaml`) runs image
`eiwac/eiwa-home:latest` with liveness/readiness probes on `/health`.

---

## 31. Cross-Compilation & Platform Abstraction

Eiwa provides first-class cross-compilation (`--target`) and declarative platform abstraction directly in user-space code. You can target Linux, Windows, macOS, and WebAssembly seamlessly without managing complex toolchains or writing platform-specific build scripts.

### 31.1 Declarative Platform Specialization & Strict Parity

Rather than relying on magic filename conventions (like `_linux.ei` or `_windows.ei`), platform specializations are declared directly on `object` and `type` definitions using target tags:

```kotlin
contract AudioDriver {
    fun playSound(frequency: Int)
}

// Specialized for Windows
object("windows") CurrentAudioDriver : AudioDriver {
    implement fun playSound(frequency: Int) {
        // Windows WinMM / WASAPI logic
        print("Playing sound on Windows")
    }
}

// Specialized for Linux and macOS (POSIX)
object("linux", "macos") CurrentAudioDriver : AudioDriver {
    implement fun playSound(frequency: Int) {
        // Linux ALSA / macOS CoreAudio logic
        print("Playing sound on POSIX")
    }
}

// Optional Universal Fallback (only needed when a generic implementation makes sense)
object CurrentAudioDriver : AudioDriver {
    implement fun playSound(frequency: Int) {
        print("Playing sound via generic driver")
    }
}
```

#### Strict Parity Rules
1. **Mandatory Contracts:** Any platform-specialized `type("...")` or `object("...")` **must implement at least one contract**. This ensures that the public API surface is identical across all operating systems.
2. **Contract Consistency Across All Variants:** If any variant with a given name is platform-specialized, **every declaration sharing that name (including any universal default fallback)** must implement the **exact same list of contracts**.
3. **No Leaked Extraneous Methods:** All methods declared inside a platform-specialized `type` or `object` must implement a method from a contract (`implement fun`) or come from a skill. Ad-hoc uncontracted methods are rejected by the compiler to prevent accidental platform lock-in.

### 31.2 FFI & Low-Level Specialization (`lib`)

Low-level C bindings represent native system APIs that naturally differ across platforms. To avoid the dangerous illusion of a unified API where C signatures differ, **`lib` blocks must have explicit, unique names per platform**:

```kotlin
// POSIX C library bindings
@Header("<stdlib.h>", "<stdio.h>", "<unistd.h>")
lib("posix") PosixProcess {
    fun popen(cmd: String, mode: String): Pointer
    fun pclose(stream: Pointer): Int
    fun chdir(path: String): Int
    fun realpath(path: String, resolved: Pointer): Pointer
}

// Windows Win32 / CRT library bindings
@Header("<stdlib.h>", "<stdio.h>", "<direct.h>")
lib("windows") Win32Process {
    @Alias("_popen")
    fun popen(cmd: String, mode: String): Pointer
    @Alias("_pclose")
    fun pclose(stream: Pointer): Int
    @Alias("_chdir")
    fun chdir(path: String): Int
    @Alias("_fullpath")
    fun fullpath(resolved: Pointer, path: String, maxLen: Int): Pointer
}
```

The compiler **strictly prohibits duplicate `lib` names** across platforms.

### 31.3 The Three-Tier Architecture

To bridge low-level native FFI to portable high-level application code, Eiwa uses a clean three-tier architecture:

1. **`lib` (FFI):** Low-level C functions with honest, platform-specific names (`PosixProcess`, `Win32Process`).
2. **`contract`:** The pure, portable public API specification (`ProcessOpsContract`).
3. **`object` / `type` (Bridge):** Platform-specialized implementations implementing the contract and delegating to their respective native `lib`:

```kotlin
contract ProcessOpsContract {
    fun runCommand(cmd: String): Int
    fun resolve(path: String, buf: Pointer): Pointer
}

object("posix") ProcessOps : ProcessOpsContract {
    implement fun runCommand(cmd: String): Int = PosixProcess.system(cmd)
    implement fun resolve(path: String, buf: Pointer): Pointer = PosixProcess.realpath(path, buf)
}

object("windows") ProcessOps : ProcessOpsContract {
    implement fun runCommand(cmd: String): Int = Win32Process.system(cmd)
    implement fun resolve(path: String, buf: Pointer): Pointer = Win32Process.fullpath(buf, path, 4096)
}

// Application code only interacts with the uniform contract via ProcessOps:
fun getNormalizedPath(path: String): String {
    val buf = Standard.gcMalloc(4096)
    val res = ProcessOps.resolve(path, buf)
    return String(res, NativeString.strlen(res))
}
```

### 31.4 Cross-Compilation CLI (`--target`)

The `--target` option is available in both the compiler backend (`eiwac`) and the developer CLI (`eiwa`):

```bash
# Build for Linux (ELF 64-bit static binary)
eiwa build --target linux -o bin/server_linux src/main.ei

# Build for Windows (PE32+ executable)
eiwa build --target windows -o bin/app.exe src/main.ei

# Build for macOS (Apple Silicon / Intel)
eiwa build --target macos -o bin/app_mac src/main.ei
```

#### Supported Target Aliases

| Alias / Name | Resolved Target Triple | Output Binary Format |
| :--- | :--- | :--- |
| `windows`, `win`, `win64` | `x86_64-windows-gnu` / `x86_64-pc-windows-msvc` | PE32+ `.exe` (COFF) |
| `windows-arm64`, `win-arm64` | `aarch64-windows-gnu` / `aarch64-pc-windows-msvc` | PE32+ ARM64 `.exe` |
| `linux`, `linux-musl`, `linux-amd64` | `x86_64-linux-musl` | ELF 64-bit static |
| `linux-arm64`, `linux-aarch64` | `aarch64-linux-musl` | ELF 64-bit ARM64 static |
| `macos`, `darwin`, `macos-arm64` | `arm64-apple-darwin` | Mach-O 64-bit arm64 |
| `macos-x86_64`, `macos-amd64` | `x86_64-apple-darwin` | Mach-O 64-bit x86_64 |
| `wasm` | `wasm32-wasi` | WebAssembly WASI |
| *Custom Triple* (e.g. `x86_64-unknown-linux-gnu`) | Exact LLVM/Zig target query | Target native format |

---

## 32. The Arest Framework (HTTP Client, Server & MCP)

**Arest** is the pragmatic web and AI protocol framework for Eiwa, inspired by modern libraries like Ktor, Retrofit, and FastMCP. It provides a complete, native ecosystem for building microservices, REST APIs, HTTP clients, and Model Context Protocol (MCP) servers.

---

### 32.1 HTTP Client (`arest.client`)

The Arest Client provides an expressive, type-safe DSL for issuing HTTP requests with pluggable transport engines and automatic Content Negotiation.

#### Creating a Client

Clients can be created with default configurations, custom builders, or specific engines:

```kotlin
import { arestClient, ArestClient } from "arest.client.client"
import { CurlEngine } from "arest.client.engine.curl_engine"

val client = arestClient {
    baseUrl("https://api.github.com")
    timeout(10000) // ms
    header("User-Agent", "Arest-Client/1.0")
    bearerAuth("ghp_secret_token")
}
```

#### Making Requests & Verbs

The client provides intuitive helpers for all standard HTTP methods:

```kotlin
// Simple GET
val res = client.get("/user")

// GET with query parameters and custom headers:
val searchRes = client.get("/search/repositories") {
    query("q", "eiwa")
    query("sort", "stars")
    header("Accept", "application/vnd.github.v3+json")
}

// POST with automatic JSON serialization from Serializable DTOs:
type CreateUserPayload(val username: String, val role: String) : Serializable + Json

val user = CreateUserPayload("alex", "admin")
val createRes = client.post("/users", user)

// PUT, PATCH, DELETE and HEAD:
val putRes = client.put("/users/42", user)
val patchRes = client.patch("/users/42", user)
val delRes = client.delete("/users/42")
val headRes = client.head("/users/42")
```

#### Inspecting the Response (`HttpResponse`)

`HttpResponse` offers rich predicates and ergonomic accessors:

```kotlin
if (res.ok) {
    print("Success: ${res.status}") // 200, 201, etc.
    print("Body: ${res.body()}")    // raw text
    
    // Automatic typed deserialization using client-configured ContentNegotiation:
    val user = res.body<UserDto>()
    print("User: ${user.username}")

    // Or parse as generic JSON AST:
    val json = res.json()
    print("Login: ${json.get("login")!!.asString()}")
} else if (res.isNotFound) {
    print("Resource was not found (404)")
} else if (res.isUnauthorized) {
    print("Bad or expired token (401)")
} else if (res.isServerError) {
    print("Server error (5xx)")
}

// Accessing response headers:
val contentType = res.contentType() // e.g. "application/json"
val customHeader = res.header("X-RateLimit-Remaining")
val cached = res.headerOrDefault("X-Cache", "MISS")
```

#### Pluggable Content Negotiation (`ContentNegotiation`)

Arest decouples data serialization and deserialization from specific formats via the `ContentNegotiation` contract:

```kotlin
contract ContentNegotiation {
    fun contentType(): String
    fun serialize(payload: Serializable): String
    fun deserialize(raw: String): SerdeValue
}
```

By default, the client uses `JsonNegotiation()`. Any wire format (YAML, Protobuf, MessagePack) can be plugged in seamlessly:

```kotlin
val client = arestClient {
    baseUrl("https://api.myapp.com")
    negotiation(CustomNegotiation())
}

// res.body<T>() automatically delegates to the client's configured negotiation:
val dto = client.get("/profile").body<ProfileDto>()
```


#### Pluggable Transport Engines (`HttpEngine`)

Arest decouples API ergonomics from network I/O through the `HttpEngine` contract:

1. **`CurlEngine` (Production):** High-performance native HTTP engine built on top of `libcurl`. Supports HTTP/1.1, HTTP/2, TLS, redirects, connection timeouts, and full streaming header/body capture.
   ```kotlin
   val client = arestClient(CurlEngine()) {
       baseUrl("https://httpbin.org")
   }
   ```

2. **`MockEngine` (Unit Testing):** Programmatic mock engine for lightning-fast, zero-network unit and integration tests:
   ```kotlin
   import { MockEngine } from "arest.client.engine.mock_engine"

   val mock = MockEngine()
   mock.on("GET", "/users/1")
       .reply(200, "{\"id\": 1, \"name\": \"Leo\"}")

   val client = arestClient(mock)
   val res = client.get("/users/1")
   assert(res.ok)
   assert(res.json().get("name")!!.asString() == "Leo")
   ```

---

### 32.2 HTTP Server & Routing (`arest.server`)

Arest provides an asynchronous, coroutine-powered HTTP server inspired by Ktor. Handlers run as receivers on `ApplicationCall` — no `call ->` lambda needed:

```kotlin
import { arest } from "arest.arest"
import { Json } from "std.json"

type User(val id: Int, val name: String) : Serializable + Json

init {
    arest(8080) {
        health()                      // GET /health -> {"status":"ok"}

        routing {
            // Static text
            get("/hello") {
                respondText("Hello from Eiwa!")
            }

            // Typed JSON serialization via ContentNegotiation
            get("/users/me") {
                respond(User(1, "Leo"))
            }

            // Path parameters  (:id or {id} syntax)
            get("/users/:id") {
                val id = pathParam("id") ?: "unknown"
                respond(User(id.toInt(), "User $id"))
            }

            // Typed body deserialization
            post("/users") {
                val user = receive<User>()
                respond(user, status = 201)
            }

            // Query params & headers
            get("/search") {
                val q    = queryOrDefault("q", "")
                val auth = header("Authorization") ?: "anonymous"
                respondText("q=$q auth=$auth")
            }
        }
    }
}
```

* **`ApplicationCall`**: Encapsulates the HTTP request/response context — headers, query params, path parameters, status codes, and body serialization.
* **`respond(Serializable)`**: Serializes any type that implements `Serializable + Json` through `ContentNegotiation`, avoiding manual `.toJson()` calls.
* **`receive<T>()`**: Deserializes the request body into a typed value using the negotiated format.
* **`pathParam(name)`**: Extracts a named segment from the matched route pattern (`:id` or `{id}`), with static routes taking priority.
* **Non-Blocking Architecture**: Driven by Eiwa's cooperative coroutines (`std.coroutines`) across multi-core `Dispatchers`.

---


### 32.3 Model Context Protocol (MCP) (`arest.mcp`)

The **Model Context Protocol** is the open standard that connects AI assistants and LLMs to external tools, data sources, and context. Arest includes a complete, spec-compliant MCP server implementation.

#### Defining Tools, Resources & Prompts

```kotlin
import { mcpServer } from "arest.mcp.mcp_builder"

init {
    val server = mcpServer {
        name = "eiwa-database-tools"
        version = "1.0.0"

        // Expose a Tool to the LLM
        tool("query_database", "Executes a SQL query against the analytical DB") { call ->
            val sql = call.argument("sql")
            val results = db.query(sql)
            call.respondText(results)
        }

        // Expose a Resource (File, URI, or contextual documentation)
        resource("config://app", "Application settings schema", "application/json") { call ->
            call.respondText("{\"env\": \"production\", \"version\": 2}")
        }

        // Expose a Prompt template
        prompt("code_review", "Prompt to guide AI code reviews") { call ->
            call.respondPrompt("Review the following Eiwa code for safety and performance:\n${call.argument("code")}")
        }
    }

    server.startStdio()
}
```

* **JSON-RPC 2.0 Compliant**: Implements the official protocol lifecycle (`initialize`, `tools/list`, `tools/call`, `resources/list`, `prompts/list`).
* **Stdio & SSE Transports**: Seamlessly plugs into AI developer tools (Claude Desktop, Cursor, Gemini IDE) via standard I/O or Server-Sent Events.


## 33. Regular Expressions (`std.regex`)

Eiwa provides regular expressions via `std.regex`, implemented as a **pure-Eiwa backtracking engine** (no C dependencies). The API mirrors Kotlin's `Regex`.

### 33.1 The `Regex` type

```kotlin
val nameRegex = Regex("^[a-z0-9._]{3,20}$")
if (!nameRegex.matches(name)) {
    // invalid username
}
```

* **`matches(input: String): Bool`**: Full-input match (the ENTIRE input must match, like Kotlin).
* **`find(input: String): MatchResult?`**: First match anywhere in the input, or `null`.
* **`findAll(input: String): List<MatchResult>`**: All non-overlapping matches in order (Kotlin's `findAll`, as a `List`).
* **`replace(input: String, replacement: String): String`**: Replaces ALL non-overlapping matches.

The pattern is compiled once per `Regex` instance (lazily, on first use) and can be reused.

### 33.2 `MatchResult`

```kotlin
val m = Regex("([0-9]+)-([0-9]+)").find("id 12-34 end")
if (m != null) {
    print(m!!.value)       // "12-34" (whole match)
    print(m!!.start)       // 3
    print(m!!.end)         // 8
    print(m!!.group(1))    // "12"
    print(m!!.group(2))    // "34"
    print(m!!.groupCount()) // 2
}
```

`groups[0]` is always the whole match; unmatched groups are returned as `""`.
The same layout applies to every element returned by `findAll`.

`start`/`end` replace Kotlin's `match.range`: there is no `Range` type in
Eiwa — `start` is `range.first` and `end` is already exclusive
(`range.last + 1`), so both feed `substring` directly:

```kotlin
var lastIndex = 0
for (Regex("[0-9]+").findAll(text)) { m ->
    val before = text.substring(lastIndex, m.start)
    lastIndex = m.end
}
```

### 33.3 `String` shortcuts

```kotlin
"hello123".matchesRegex("[a-z]+[0-9]+")   // true
"abc123".findRegex("[0-9]+")              // MatchResult("123")
"a12b3".findAllRegex("[0-9]+")            // [MatchResult("12"), MatchResult("3")]
"a1b2".replaceRegex("[0-9]", "#")         // "a#b#"
```

### 33.4 Supported syntax

Literals, `.` (any char except newline), escapes (`\d \D \w \W \s \S \n \t \r` and escaped metacharacters like `\.` `\\`), character classes (`[abc]`, `[a-z]`, `[^0-9]`), anchors (`^`, `$`), greedy quantifiers (`*`, `+`, `?`, `{n}`, `{n,}`, `{n,m}`), capturing groups `(...)` and alternation (`|`).

> **Note:** the engine is a recursive backtracker — fine for typical validation/extraction patterns, but avoid pathological nested quantifiers on large inputs.

## 34. File System Access (`std.fs`)

File I/O and directory listing live in `std.fs`, backed by thin native
helpers (POSIX `dirent` / Windows `FindFirstFile`, same contract on both).

### 34.1 `File` — read, write, delete, exists

```kotlin
import { File } from "std.fs"

init {
    File.write("/tmp/demo/hello.txt", "hi")
    println(File.read("/tmp/demo/hello.txt")) // "hi"
    assert(File.exists("/tmp/demo/hello.txt"))
    assert(File.delete("/tmp/demo/hello.txt"))
}
```

`File(path)` also works as an instance (`File("/tmp/x").read()`), and the
companion shortcuts (`File.read(path)`, `File.write(path, content)`,
`File.delete(path)`, `File.exists(path)`) cover the same operations.
`readOrNull()` / `File.readOrNull(path)` return `String?` (`null` when the file
cannot be opened or read completely); `read()` keeps the legacy behavior:
prints `Error opening file` and returns `""`. `write` returns `Bool`.

### 34.2 `Dir` — list directory entries

```kotlin
import { Dir } from "std.fs"

init {
    val names = Dir.names("/tmp/demo") // List<String>, no . / ..
    assert(names.contains("hello.txt"))
}
```

`Dir.names(path): List<String>` returns entry names (files and subdirs,
excluding `.` and `..`). An unreadable directory returns an empty list
instead of throwing — filter or match suffixes in plain code:

```kotlin
import { Dir } from "std.fs"
import { MutableList } from "std.collections"

fun yamls(dir: String): List<String> {
    val out: MutableList<String> = MutableList<String>()
    val files = Dir.names(dir)
    repeat(files.size()) { i ->
        val file = files.get(i)
        if (file.length > 5 && file.substring(file.length - 5, file.length) == ".yaml") {
            out.add(file.substring(0, file.length - 5))
        }
    }
    return out.freeze()
}
```

## 35. Compiler Diagnostics (`std.diagnostics`)

`std.diagnostics` centralizes compiler-style diagnostic rendering in Eiwa with
parity to Stage 0 (ADR 49/83): colored severity headers, `--> file:line:col`,
source snippets with gutter and `^` caret, optional `help:` hints, stderr output,
and `NO_COLOR`/`TERM=dumb`/TTY detection.

```kotlin
import { Diagnostic, ListReporter, Severity, Span, renderDiagnostic } from "std.diagnostics"

init {
    val span = Span("app.ei", 2, 3, 2)
    val rendered = renderDiagnostic(span, Severity.ERROR, "bad value", "val y = 2\n", "check y", false)
    assert(rendered.indexOf("  --> app.ei:2:3") >= 0)
    assert(rendered.indexOf("   |   ^") >= 0)

    val reporter = ListReporter()
    reporter.report(Diagnostic(span, "deprecated", Severity.WARNING))
    assert(reporter.hasErrors() == false)
}
```

API: `Severity` (`ERROR`, `WARNING`, `NOTE`, `HELP`, `ICE`),
`Span(file, line, col, length)` with `endCol()`/`merge(other)`,
`Diagnostic(span, message, severity, hint)`, `Reporter` with
`TextReporter` (writes to stderr via `printDiagnostic`) and `ListReporter`
(`count/get/hasErrors`), plus `useColors`, `renderDiagnostic`,
`printDiagnostic`, `renderICE`, and `printICE`. Compiler-specific positioned
errors use the compiler's own error type; `std.exceptions.Exception` remains a
plain single-message user exception.
