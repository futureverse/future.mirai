#' @tags nbrOfWorkers
#' @tags detritus-files
#' @tags mirai_cluster
#' @tags skip_on_cran

library(future)

message("*** nbrOfFreeWorkers() right after launching a future ...")

## The dispatcher may not yet have counted a just-launched task. This is
## a rare race condition, which is why we try many times
mirai::daemons(2)
plan(future.mirai::mirai_cluster)
for (ii in 1:1000) {
  f <- future({ Sys.sleep(0.02); 42L })
  free <- nbrOfFreeWorkers()
  if (!resolved(f)) stopifnot(free == 1L)
  stopifnot(value(f) == 42L)
}

plan(sequential)
mirai::daemons(0)

message("*** nbrOfFreeWorkers() right after launching a future ... DONE")
