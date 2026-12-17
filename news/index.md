# Changelog

## Version (development version)

### Significant Changes

- **future** is now imported, not attached, when **future.mirai** is
  loaded. Code that relied on
  [`library(future.mirai)`](https://future.mirai.futureverse.org) also
  attaching **future**, e.g. to call
  [`plan()`](https://future.futureverse.org/reference/plan.html) or
  [`future()`](https://future.futureverse.org/reference/future.html)
  unqualified, now needs
  [`library(future)`](https://future.futureverse.org) or `future::`
  prefixes.

### Miscellaneous

- Debug output is now controlled by R option `future.debug`, or
  environment variable `R_FUTURE_DEBUG`, as for other future backends. R
  option `future.mirai.debug` and environment variable
  `R_FUTURE_MIRAI_DEBUG` are no longer used.

### Bug Fixes

- [`nbrOfFreeWorkers()`](https://future.futureverse.org/reference/nbrOfWorkers.html)
  for `mirai_cluster` could report a worker as free right after a future
  had been launched on it, because the mirai dispatcher had not yet
  counted the task.

- [`resolved()`](https://future.futureverse.org/reference/resolved.html)
  and [`result()`](https://future.futureverse.org/reference/result.html)
  on an already-collected `mirai_multisession` future could read and
  consume `immediateCondition`s written by other running futures.

- [`result()`](https://future.futureverse.org/reference/result.html) on
  a canceled `mirai` future whose worker still produced a `FutureResult`
  (e.g. `cancel(f, interrupt = FALSE)` or after already collecting the
  result) returned the `FutureResult` instead of signaling a
  `FutureCanceledError`.

- [`result()`](https://future.futureverse.org/reference/result.html) on
  a canceled and interrupted mirai future signaled a
  `FutureInterruptError` instead of a `FutureCanceledError`.

- [`listFutures()`](https://future.futureverse.org/reference/FutureBackend-class.html)
  did not list the active futures of the backend.

## Version 1.1.0

CRAN release: 2026-10-24

### Significant Changes

- `mirai_multisession` futures no longer export extra, non-needed data
  to each mirai worker, resulting in significantly lower memory usage
  and faster launch of every future.

- Global variables named `.args`, `.expr`, `.timeout`, or `.compute` are
  now allowed also with mirai futures.

### Bug Fixes

- Waiting for an available worker with a timeout greater than 60 seconds
  could take much longer than that.

- [`nbrOfFreeWorkers()`](https://future.futureverse.org/reference/nbrOfWorkers.html)
  would produce an error when the number of queued and executing tasks
  exceeded the number of available workers.

- `waitForWorker()` evaluated
  [`nbrOfWorkers()`](https://future.futureverse.org/reference/nbrOfWorkers.html)
  against the current global plan rather than the current backend.

- [`result()`](https://future.futureverse.org/reference/result.html) on
  a `mirai_multisession` future dropped immediate conditions, despite
  already being signaled.

- [`resolved()`](https://future.futureverse.org/reference/resolved.html)
  on a `mirai_multisession` future did not signal conditions early when
  the future was resolved.

- If mirai daemons were configured without a dispatcher,
  [`MiraiFutureBackend()`](https://future.mirai.futureverse.org/reference/MiraiFutureBackend.md)
  signaled a plain error instead of a `FutureError`.

- If [`result()`](https://future.futureverse.org/reference/result.html)
  on a mirai future detected a mirai `errorValue` not explicitly
  handled, the future’s internal state was never updated.

- Global variables named `.args`, `.expr`, `.timeout`, or `.compute`
  produced a “clash with argument names of mirai::mirai()” error for
  legacy reasons in **future** (\< 1.40.0) \[2025-04-10\].

- Switching to a new plan (e.g. `plan(sequential)`) while mirai futures
  were still running could produce a confusing error when querying such
  an interrupted future later on.

## Version 1.0.0

CRAN release: 2026-06-22

### Significant Changes

- Changed the package license to permissive Apache License (\>= 2).

### Documentation

- Add ‘Launch mirai workers via HPC job scheduler’ section to
  [`help("mirai_cluster", package = "future.mirai")`](https://future.mirai.futureverse.org/reference/mirai_cluster.md).

## Version 0.10.1

CRAN release: 2025-07-10

### Bug Fix

- If a mirai future that was terminated abruptly (e.g. via
  [`tools::pskill()`](https://rdrr.io/r/tools/pskill.html) or by the
  operating system), then it was not detected as such. Instead it
  resulted in an unexpected error that could not be recovered from. Now
  it is detected and a `FutureInterruptError` is signaled, which can
  then be handled and the future may be
  [`reset()`](https://future.futureverse.org/reference/reset.html).

- [`result()`](https://future.futureverse.org/reference/result.html) on
  an interrupted mirai future would only throw FutureInterruptError the
  first time. Succeeding calls would result in other errors.

- [`resolved()`](https://future.futureverse.org/reference/resolved.html)
  on a mirai future already known to be interrupted would re-query the
  mirai object, instead of returning TRUE immediately.

## Version 0.10.0

CRAN release: 2025-06-05

### New Features

- Now ‘mirai’ futures can be canceled using
  [`cancel()`](https://future.futureverse.org/reference/cancel.html),
  which also interrupts them by default, which in turn frees up compute
  resources sooner. Map-reduce APIs such as **future.apply**,
  **doFuture**, and **furrr** can take advantage of this by canceling
  all non-resolved futures whenever they detect an error in one of the
  futures. Also, canceled futures can be
  [`reset()`](https://future.futureverse.org/reference/reset.html) and
  thereafter relaunched, possibly on another future backend.

- Now ‘mirai_multisession’ futures relay `immediateCondition`s in near
  real-time, e.g. `progression` conditions signaled by the **progressr**
  package.

## Version 0.2.2

CRAN release: 2024-07-03

### Miscellaneous

- Internal updates for **mirai** (\>= 1.1.0),
  e.g. [`mirai::daemons()`](https://mirai.r-lib.org/reference/daemons.html)
  argument `resilience` is being removed.

## Version 0.2.1

CRAN release: 2024-05-15

### Bug Fix

- [`nbrOfWorkers()`](https://future.futureverse.org/reference/nbrOfWorkers.html)
  and
  [`nbrOfFreeWorkers()`](https://future.futureverse.org/reference/nbrOfWorkers.html)
  did not handle mirai dispatcher errors. Because those are integers,
  these functions would return the error integer value instead of giving
  a `FutureError`.

## Version 0.2.0

CRAN release: 2024-04-18

- First public release.

## Version 0.1.1

### Miscellaneous

- Align code with **mirai** 0.9.1.

## Version 0.1.0

### Significant Changes

- A working, proof-of-concept implementation.
