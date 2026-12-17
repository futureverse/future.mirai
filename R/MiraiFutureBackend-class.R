#' A future backend based on the 'mirai' framework
#'
#' Set up the future parameters.
#'
#' @inheritParams future::FutureBackend
#'
#' @param \ldots Additional arguments passed to `Future()`.
#'
#' @return An object of class `MiraiFutureBackend`.
#'
#' @aliases MiraiMultisessionFutureBackend
#' @importFrom utils capture.output
#' @importFrom mirai is_error_value status
#' @importFrom future FutureError MultiprocessFutureBackend
#' @keywords internal
#' @export
MiraiFutureBackend <- function(...) {
  status <- status()

  daemons <- status[["daemons"]]
  if (is_error_value(daemons)) {
    reason <- paste(capture.output(print(daemons)), collapse = "\n")
    stop(FutureError(sprintf("Cannot set up mirai future backend. mirai::status() failed to communicate with dispatcher: %s", reason)))
  }

  if (status[["connections"]] == 0L) {
    stop(FutureError(sprintf("Mirai futures require that at least one mirai daemon is available. mirai::status() reports:\n%s", paste(capture.output(print(status)), collapse = "\n"))))
  }

  ## Assert that a mirai dispatcher is in place, which is
  ## required to protect against launching too many workers
  dispatcher <- !is.null(status[["mirai"]])
  if (!dispatcher) {
    stop(FutureError(sprintf("Mirai futures require that the mirai daemons are configured to use a dispatcher (dispatcher = TRUE). If not, there is a risk of launching an unlimited number of mirai processes. This requirement might be relaxed in future versions of the %s package. mirai::status() reports:\n%s", sQuote(.packageName), paste(capture.output(print(status)), collapse = "\n"))))
  }

  core <- MultiprocessFutureBackend(
    reg = "workers-mirai",
    dispatcher = dispatcher,
    shutdown = FALSE,
    ...
  )
  core[["futureClasses"]] <- c("MiraiFuture", core[["futureClasses"]])
  core <- structure(core, class = c("MiraiFutureBackend", class(core)))
  core
}
attr(MiraiFutureBackend, "tweakable") <- attr(MultiprocessFutureBackend, "tweakable")


#' @importFrom mirai mirai
#' @importFrom future launchFuture
#' @export
launchFuture.MiraiFutureBackend <- function(backend, future, ...) {
  debug <- isTRUE(getOption("future.debug"))
  if (debug) {
    mdebugf_push("launchFuture() for %s ...", class(backend)[1])
    on.exit(mdebug_pop())
  }

  stop_if_not(nbrOfWorkers(backend) > 0L)
  
  ## Wait for a free worker
  waitForWorker(backend, registry = FutureRegistry, debug = debug)
  
  ## Record 'backend' in future for now
  future[["backend"]] <- backend

  ## Is there 'workers' field?
  workers <- backend[["workers"]]
  if (!is.null(workers)) future[["workers"]] <- workers

  data <- getFutureData(future)

  future[["state"]] <- "submitted"
  mirai <- mirai(future:::evalFuture(data), data = data)
  future[["mirai"]] <- mirai
  future[["state"]] <- "running"

  ## Allocate future to worker
  reg <- backend[["reg"]]
  FutureRegistry(reg, action = "add", future = future, earlySignal = FALSE)

  stopifnot(inherits(future[["mirai"]], "mirai"))

  invisible(future)
}


#' @importFrom future cancel stopWorkers
#' @export
stopWorkers.MiraiFutureBackend <- function(backend, ...) {
  debug <- isTRUE(getOption("future.debug"))
  if (debug) {
    mdebugf_push("stopWorkers() for %s ...", class(backend)[1])
    on.exit(mdebug_pop())
  }
    
  reg <- backend[["reg"]]
  futures <- FutureRegistry(reg, action = "list", earlySignal = FALSE)
  if (debug) mdebugf("Number of active futures: %d", length(futures))
  
  if (length(futures) > 0L) {
    ## Enable interrupts temporarily, if disabled
    if (!isTRUE(backend[["interrupts"]])) {
      backend[["interrupts"]] <- TRUE
      on.exit(backend[["interrupts"]] <- FALSE, add = TRUE)
    }
  
    ## Cancel and interrupt all futures, which terminates the workers
    if (debug) mdebugf_push("Cancel and interrupt futures ...")
    futures <- lapply(futures, FUN = cancel, interrupt = TRUE)
    if (debug) mdebugf_pop()
  
    ## Erase registry
    futures <- FutureRegistry(reg, action = "reset")
  }

  ## Stop workers?
  if (backend[["shutdown"]]) {
    if (debug) {
      mdebug("Mirai daemons:")
      mprint(mirai::status())
    }
    mirai::daemons(n = 0L)
    if (debug) mdebug("Mirai daemons shut down")
  }

  backend
}


#' @importFrom future nbrOfWorkers FutureError
#' @importFrom mirai is_error_value status
#' @export
nbrOfWorkers.MiraiFutureBackend <- function(evaluator) {
  res <- status()
  daemons <- res[["daemons"]]
  if (is_error_value(daemons)) {
    reason <- paste(capture.output(print(daemons)), collapse = "\n")
    stop(FutureError(sprintf("Cannot infer number of mirai workers. mirai::status() failed to communicate with dispatcher: %s", reason)))
  }
  
  workers <- res[["connections"]]
  stop_if_not(is.numeric(workers), length(workers) == 1L)

  mirai <- res[["mirai"]]
  if (is.null(mirai)) return(0L)

  workers
}

#' @importFrom future nbrOfFreeWorkers FutureError
#' @importFrom mirai is_error_value status unresolved
#' @export
nbrOfFreeWorkers.MiraiFutureBackend <- function(evaluator, background = FALSE, ...) {
  backend <- evaluator
  res <- status()
  daemons <- res[["daemons"]]
  if (is_error_value(daemons)) {
    reason <- paste(capture.output(print(daemons)), collapse = "\n")
    stop(FutureError(sprintf("Cannot infer number of free mirai workers. mirai::status() failed to communicate with dispatcher: %s", reason)))
  }
  
  workers <- res[["connections"]]
  stop_if_not(is.numeric(workers), length(workers) == 1L)

  mirai <- res[["mirai"]]
  if (is.null(mirai)) return(0L)
  
  used <- mirai[["awaiting"]] + mirai[["executing"]]

  ## The dispatcher may not yet have counted a just-launched task, so also
  ## count the registered futures that are still running
  reg <- backend[["reg"]]
  futures <- FutureRegistry(reg, action = "list", earlySignal = FALSE)
  running <- vapply(futures, FUN = function(f) unresolved(f[["mirai"]]), FUN.VALUE = NA)
  used <- max(used, sum(running))

  workers <- max(0L, workers - used)
  stop_if_not(is.numeric(workers), is.finite(workers), workers >= 0)
  
  workers
}


#' Check on the status of a future task.
#' @return boolean indicating the task is finished (TRUE) or not (FALSE)
#' @importFrom mirai unresolved
#' @importFrom future resolved run
#' @keywords internal
#' @export
resolved.MiraiFuture <- function(x, ...) {
  debug <- isTRUE(getOption("future.debug"))
  if (debug) {
    mdebugf_push("resolved() for %s ...", class(x)[1])
    on.exit(mdebug_pop())
  }

  args <- list(...)
  if (x[["state"]] == "created") { # Not yet submitted to queue (iff lazy)
    if (isFALSE(args[["run"]])) return(FALSE)
    if (debug) mdebug("just created; launching")
    x <- run(x)
    stopifnot(inherits(x[["mirai"]], "mirai"))
    return(FALSE)
  }

  early <- !isFALSE(args[[".signalEarly"]])

  if (!is.null(x[["result"]]) || x[["state"]] %in% c("finished", "failed", "canceled", "interrupted")) {
    if (debug) mdebug("already resolved")
    if (early) signalEarly(x, ...)
    return(TRUE)
  }

  if (debug) mdebug_push("mirai::unresolved() ...")
  mirai <- x[["mirai"]]
  stopifnot(inherits(mirai, "mirai"))
  res <- unresolved(mirai)
  if (debug) {
    mstr(res)
    mdebug_pop()
  }
  res <- !res

  if (res && early) signalEarly(x, ...)

  res
}


#' @importFrom future result FutureCanceledError FutureInterruptError
#' @export
result.MiraiFuture <- function(future, ...) {
  debug <- isTRUE(getOption("future.debug"))
  if (debug) {
    mdebugf_push("result() for %s ...", class(future)[1])
    mdebugf("Future state: %s", sQuote(future[["state"]]))
    on.exit(mdebug_pop())
  }

  ## Has the result already been collected?
  result <- future[["result"]]
  if (!is.null(result)) {
    result <- discardResultOfCanceledFuture(future, result)
    if (inherits(result, "FutureError")) stop(result)
    return(result)
  }

  state <- future[["state"]]

  backend <- future[["backend"]]
  reg <- backend[["reg"]]

  if (debug) t0 <- proc.time()
  result <- mirai_collect_future(future)
  if (debug) {
    dt <- proc.time() - t0
    dt <- dt[dt > 0]
    dt_str <- paste(sprintf("%s=%gs", names(dt), dt), collapse = ", ")
    mdebugf("collected mirai in %s", dt_str)
    mdebugf("mirai result class: %s", class(result)[1])
  }

  if (inherits(result, "errorValue")) {
    if (debug) mdebugf("mirai error value: %s", result)
    
    label <- sQuoteLabel(future)

    if (result %in% c(19L, 20L)) {
      stop_if_not(state %in% c("canceled", "interrupted", "running"))
      
      if (result == 19L) {
        ## "If a daemon crashes or terminates unexpectedly during evaluation,
        ##  an 'errorValue' 19 (Connection reset) is returned."
        ## Source: help("collect_mirai", package = "mirai")
        event <- sprintf("was terminated while %s", state)
      } else if (result == 20L) {
        ## "Stops a 'mirai' if still in progress, causing it to resolve
        ##  immediately to an 'errorValue' 20 (Operation canceled)."
        ## Source: help("stop_mirai", package = "mirai")
        event <- if (state %in% "running") {
          sprintf("failed for unknown reason while %s", state)
        } else {
          sprintf("was %s", state)
        }
      }

      where <- if (inherits(future, "MiraiMultisessionFuture")) "localhost" else "a mirai daemon"
      msg <- sprintf("Future (%s) of class %s %s, while running on %s (error code %d)", label, class(future)[1], event, where, result)
      if (debug) mdebug(msg)
      if (state %in% "canceled") {
        result <- FutureCanceledError(msg, future = future)
      } else {
        future[["state"]] <- "interrupted"
        result <- FutureInterruptError(msg, future = future)
      }
      future[["result"]] <- result
      ## stopWorkers() may already have erased the registry
      if (FutureRegistry(reg, action = "contains", future = future)) {
        FutureRegistry(reg, action = "remove", future = future)
      }
      stop(result)
    }

    future[["state"]] <- "failed"
    msg <- sprintf("Failed to retrieve results from %s (%s). The mirai framework reports on error value %s", class(future)[1], label, result)
    if (debug) mdebug(msg)
    result <- FutureError(msg, future = future)
    future[["result"]] <- result
    ## stopWorkers() may already have erased the registry
    if (FutureRegistry(reg, action = "contains", future = future)) {
      FutureRegistry(reg, action = "remove", future = future)
    }
    stop(result)
  }

  future[["result"]] <- result
  future[["state"]] <- "finished"

  ## stopWorkers() may already have erased the registry
  if (FutureRegistry(reg, action = "contains", future = future)) {
    FutureRegistry(reg, action = "remove", future = future)
  }

  result <- discardResultOfCanceledFuture(future, result)
  if (inherits(result, "FutureError")) stop(result)

  result
}


#' @importFrom mirai call_mirai
mirai_collect_future <- function(future) {
  mirai <- future[["mirai"]]
  stopifnot(inherits(mirai, "mirai"))
  call_mirai(mirai)$data
}


#' @importFrom future interruptFuture
#' @importFrom mirai stop_mirai
#' @export
interruptFuture.MiraiFutureBackend <- function(backend, future, ...) {
  debug <- isTRUE(getOption("future.debug"))
  if (debug) {
    mdebugf_push("interruptFuture(<%s>, future = <%s>, ...) ...", class(backend)[1], class(future)[1])
    on.exit(mdebug_pop())
  }

  if (!isTRUE(backend[["interrupts"]])) {
    if (debug) mdebug("Skipping, because interrupts are disabled for this backend")
    return(future)
  }

  mirai <- future[["mirai"]]
  stopifnot(inherits(mirai, "mirai"))
  stop_mirai(mirai)
  future[["state"]] <- "interrupted"
  future
}


#' Mirai-based cluster futures
#'
#' _WARNING: This function must never be called.
#'  It may only be used with [future::plan()]_
#'
#' @inheritParams future::Future
#'
#' @param \ldots Not used.
#'
#' @return Nothing.
#'
#' @section Launch mirai workers via HPC job scheduler:
#'
#' If you have access to a high-performance-compute (HPC) environment
#' with a job scheduler, you can use **future.mirai** and **mirai**
#' to run parallel workers distributed on the computer cluster.
#' How to set these workers up is explained in [mirai::cluster_config()],
#' which should work for our most common job schedulers, e.g. Slurm,
#' Sun/Son of/Oracle/Univa/Altair Grid Engine (SGE), OpenLava,
#' Load Sharing Facility (LSF), and TORQUE/PBS.
#'
#' _Note: Not all compute clusters support running **mirai** workers
#' this way. This is because **mirai** workers need to establish a
#' TCP connection back to the machine that launched the workers, but some
#' systems have security policies disallowing such connections from
#' being established. This is often configured in the firewall and
#' can only be controlled by the admins. If your system has such
#' rules, you will find that the mirai jobs are launched and running
#' on the scheduler, but we will wait forever for the mirai workers
#' to connect back, i.e. `mirai::info()[["connections"]]` is always
#' zero in the below example._
#'
#' Briefly, to launch a cluster of mirai workers on an HPC cluster, we
#' need to:
#'
#'  1. configure [mirai::cluster_config()] for the job scheduler,
#'
#'  2. use configuration to launch workers using [mirai::daemons()].
#'
#' The first step is specific to each job scheduler and this is where
#' you control things such as how much memory each worker gets, for
#' how long they may run, and which environment modules to load, if any.
#' The second step is the same regardless of job scheduler.
#' Here is an example for how to run parallel mirai workers on a
#' Slurm scheduler and then use these in futureverse.
#'
#' ```r
#' library(future)
#'
#' # Here we give each worker 200 MiB of RAM and a maximum of one hour
#' # to run. Unless we specify '--cpus-per-task=N', each mirai worker
#' # is allotted one CPU core, which prevents nested parallelization. 
#' # R is provided via environment module 'r' on this cluster.
#' config <- mirai::cluster_config(command = "sbatch", options = "
#'   #SBATCH --job-name=mirai
#'   #SBATCH --time=01:00:00
#'   #SBATCH --mem=200M
#'   module load r
#' ")
#'
#' # -------------------------------------------------------------------
#' # Launch eight mirai workers, via equally many jobs, wait for all of
#' # them to become available, and use them in futureverse
#' # -------------------------------------------------------------------
#' workers <- 8
#' mirai::daemons(n = workers, url = mirai::host_url(), remote = config)
#' while(mirai::info()[["connections"]] < workers) Sys.sleep(1.0)
#' plan(future.mirai::mirai_cluster)
#' 
#' # Verify that futures are resolved on a compute node
#' f <- future({
#'   data.frame(
#'      hostname = Sys.info()[["nodename"]],
#'            os = Sys.info()[["sysname"]],
#'     osVersion = utils::osVersion,
#'         cores = unname(parallelly::availableCores()),
#'       modules = Sys.getenv("LOADEDMODULES")
#'   )
#' })
#' info <- value(f)
#' print(info)
#' #>   hostname    os                osVersion cores  modules
#' #> 1      n12 Linux Linux Ubuntu 24.04.3 LTS     1  r/4.5.2
#' 
#' # Shut down parallel workers
#' plan(sequential)
#' mirai::daemons(0)
#' ```
#'
#' If you are on SGE, you can use the following configuration:
#'
#' ```r
#' config <- mirai::cluster_config(command = "qsub", options = "
#'   #$ -N mirai
#'   #$ -j y
#'   #$ -cwd
#'   #$ -l h_rt=01:00:00
#'   #$ -l mem_free=200M
#'   module load r
#' ")
#' ```
#'
#' Everything else is the same.
#'
#' _Comment_: [mirai::cluster_config()] configures the jobs to run vanilla
#' POSIX shells, i.e. `/bin/sh`. This might be too strict for some users.
#' If your setup requires your jobs to be run using Bash (`/bin/bash`), you
#' can tweak the configuration `config` object manually to do so;
#'
#' ```r
#' config$command <- "/bin/bash"
#' config$args <- sub("/bin/sh", config$command, config$args)
#' ```
#'
#' @example incl/mirai_cluster.R
#'
#' @importFrom future future
#' @export
mirai_cluster <- function(..., envir = parent.frame()) {
  stop("INTERNAL ERROR: The future.mirai::mirai_cluster() function must never be called directly")
}
class(mirai_cluster) <- c("mirai_cluster", "mirai", "multiprocess", "future", "function")
attr(mirai_cluster, "init") <- TRUE
attr(mirai_cluster, "factory") <- MiraiFutureBackend
attr(mirai_cluster, "tweakable") <- attr(MiraiFutureBackend, "tweakable")
## Workaround for future (<= 1.83.0) + R (4.1.0-4.5.3): ensure attribute names
## differ from future::sequential so future:::all.equal.future() returns early
## instead of comparing 'factory' function environments (which hits a base R
## bug in all.equal.function() when current is NULL -> node stack overflow).
attr(mirai_cluster, "untweakable") <- character(0L)
