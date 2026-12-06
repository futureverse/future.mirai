#' @tags MiraiFutureBackend
#' @tags detritus-files
#' @tags mirai_cluster mirai_multisession

library(future)
library(future.mirai)

options(future.debug = TRUE)

message("*** MiraiFutureBackend ...")


## ---------------------------------------------------------
## tweak() on active mirai_multisession strategy
## ---------------------------------------------------------
message("- tweak() on active mirai_multisession strategy ...")

plan(future.mirai::mirai_multisession, workers = 2)
stopifnot(nbrOfWorkers() == 2L)

## Create a future to verify backend works
f <- future(42)
v <- value(f)
stopifnot(v == 42)

r <- resolved(f)
message("Resolved: ", r)

r <- result(f)
print(r)

## Calling tweak() on the active plan must NOT shut down active daemons
## or cancel running futures
f_running <- future({ Sys.sleep(0.5); 99L })
cur <- plan()
tweaked0 <- tweak(cur)
tweaked1 <- tweak(cur, gc = TRUE)
stopifnot(
  is.null(attr(tweaked1, "backend", exact = TRUE)),
  mirai::status()[["connections"]] == 2L,
  identical(value(f_running), 99L)
)

## The tweaked strategy works when passed to plan()
plan(tweaked1)
stopifnot(nbrOfWorkers() == 2L, identical(value(future(7L)), 7L))

plan(sequential)

message("- tweak() on active mirai_multisession strategy ... DONE")


## ---------------------------------------------------------
## Global variables named after mirai::mirai() formals
## ---------------------------------------------------------
message("- globals named after mirai::mirai() formals ...")

plan(future.mirai::mirai_multisession, workers = 2)

## '.args' is a formal argument of mirai::mirai(), but globals are
## passed via a single 'data' argument rather than being spread as
## named arguments to mirai(), so a global named '.args' (or '.expr',
## '.timeout', '.compute') must *not* clash and must resolve fine.
.args <- 42
f <- future(.args)
v <- value(f)
stopifnot(v == 42)

plan(sequential)

message("- globals named after mirai::mirai() formals ... DONE")


## ---------------------------------------------------------
## interruptFuture.MiraiFutureBackend() via cancel()
## ---------------------------------------------------------
message("- interruptFuture.MiraiFutureBackend() via cancel() ...")

plan(future.mirai::mirai_multisession, workers = 2)

## Create a long-running future
f <- future({
  Sys.sleep(60)
  42
})

r <- resolved(f)
message("Resolved: ", r)
stopifnot(!isTRUE(r))

## Cancel/interrupt the future
f <- cancel(f, interrupt = TRUE)
stopifnot(f[["state"]] == "canceled")

r <- resolved(f)
message("Resolved: ", r)

## Trying to get the value should produce a FutureInterruptError
res <- tryCatch(value(f), error = identity)
print(res)
stopifnot(inherits(res, "FutureInterruptError"))

plan(sequential)

message("- interruptFuture.MiraiFutureBackend() via cancel() ... DONE")


message("- stopWorkers.MiraiFutureBackend() with active futures ...")

plan(future.mirai::mirai_multisession, workers = 2, interrupts = FALSE)

message("nbrOfWorkers(): ", nbrOfWorkers())
message("nbrOfFreeWorkers(): ", nbrOfFreeWorkers())

## Create a long-running future
f <- future({
  Sys.sleep(60)
  42
})

r <- resolved(f)
message("Resolved: ", r)
stopifnot(!isTRUE(r))

## Direct interruptFuture() must respect backend[["interrupts"]] == FALSE
backend <- plan("backend")
f <- interruptFuture(backend, future = f)
stopifnot(f[["state"]] == "running")

## Forces stopWorkers()
plan(sequential)

stopifnot(length(future.mirai:::.debug$stack) == 0L)

## Assert FutureInterruptError
res <- tryCatch(value(f), error = identity)
print(res)
stopifnot(inherits(res, "FutureInterruptError"))
stopifnot(!grepl("INTERNAL ERROR", conditionMessage(res)))

message("- stopWorkers.MiraiFutureBackend() with active futures ... DONE")


## ---------------------------------------------------------
## Error when no mirai daemons are available
## ---------------------------------------------------------
message("- Error when no mirai daemons ...")

## Make sure no daemons are running
mirai::daemons(0)

## Try to create a MiraiFutureBackend without daemons
MiraiFutureBackend <- future.mirai:::MiraiFutureBackend
res <- tryCatch({
  MiraiFutureBackend()
}, error = identity)
print(res)
stopifnot(inherits(res, "FutureError"))
stopifnot(grepl("at least one mirai daemon", conditionMessage(res)))

message("- Error when no mirai daemons ... DONE")


## ---------------------------------------------------------
## mirai_cluster() function should always error when called directly
## ---------------------------------------------------------
message("- mirai_cluster() direct call ...")

res <- tryCatch({
  future.mirai::mirai_cluster()
}, error = identity)
print(res)
stopifnot(inherits(res, "error"))
stopifnot(grepl("must never be called directly", conditionMessage(res)))

message("- mirai_cluster() direct call ... DONE")


## ---------------------------------------------------------
## resolved.MiraiFuture() with lazy future (state = "created")
## ---------------------------------------------------------
message("- resolved.MiraiFuture() for lazy future ...")

plan(future.mirai::mirai_multisession, workers = 2)

## Create a lazy future - it stays in "created" state until resolved
f <- future({ 42 }, lazy = TRUE)
stopifnot(f[["state"]] == "created")

## resolved() should launch the future
r <- resolved(f)
message("  resolved: ", r)
## After resolved() is called on a lazy future, it should be submitted
stopifnot(f[["state"]] %in% c("running", "finished"))

## Get the value
v <- value(f)
stopifnot(v == 42)

## resolved() must not block when earlySignal = TRUE
f_slow <- future({ Sys.sleep(2); 42L })
f_slow[["earlySignal"]] <- TRUE
t0 <- proc.time()[3]
r <- resolved(f_slow)
dt <- proc.time()[3] - t0
message(sprintf("  resolved(f_slow) = %s in %.2fs", r, dt))
stopifnot(isFALSE(r), dt < 1.5)
stopifnot(identical(value(f_slow), 42L))

plan(sequential)

message("- resolved.MiraiFuture() for lazy future ... DONE")


## ---------------------------------------------------------
## nbrOfFreeWorkers.MiraiFutureBackend()
## ---------------------------------------------------------
message("- nbrOfFreeWorkers.MiraiFutureBackend() ...")

plan(future.mirai::mirai_multisession, workers = 2)

free <- nbrOfFreeWorkers()
message("  free workers: ", free)
stopifnot(is.numeric(free), free >= 0, free <= nbrOfWorkers())

## Create a future that takes some time
f <- future({ Sys.sleep(2); 42 })

## Check free workers while future is running
Sys.sleep(0.5)
free_during <- nbrOfFreeWorkers()
message("  free workers during execution: ", free_during)

## Wait for future to complete
v <- value(f)
stopifnot(v == 42)

## Check free workers after completion
free_after <- nbrOfFreeWorkers()
message("  free workers after: ", free_after)
stopifnot(free_after == nbrOfWorkers())

plan(sequential)

message("- nbrOfFreeWorkers.MiraiFutureBackend() ... DONE")


## ---------------------------------------------------------
## waitForWorker() timeout
## ---------------------------------------------------------
message("- waitForWorker() timeout ...")

ovalue <- options(future.wait.timeout = 0.5)
plan(future.mirai::mirai_multisession, workers = I(1L))

f1 <- future({ Sys.sleep(2); 42 })

res <- tryCatch(future(1), error = identity)
print(res)
stopifnot(inherits(res, "FutureError"))

plan(sequential)
options(ovalue)

message("- waitForWorker() timeout ... DONE")


message("*** MiraiFutureBackend ... DONE")
