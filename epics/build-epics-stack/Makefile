.RECIPEPREFIX := >
.DEFAULT_GOAL := all

INSTALL_MAKEFILE := $(abspath $(lastword $(MAKEFILE_LIST)))
INSTALL_MODULE_FILE := $(dir $(INSTALL_MAKEFILE))build-module.sh

#=============================================
# Config
#=============================================
DIR        = /epics
EPICS_BASE = $(DIR)/base
MODULES    = $(DIR)/modules

EPICS_BASE_REPO = https://github.com/epics-base/epics-base.git
EPICS_BASE_TAG  = R7.0.10

SYNAPPS_CONFIG_REPO = https://github.com/EPICS-synApps/configure.git
ALLMOTION_REPO = https://github.com/lijiece/allmotion.git
ALLMOTION_REF  = main

# Shell procedures receive these values through the environment.
export EPICS_BASE MODULES EPICS_BASE_REPO EPICS_BASE_TAG SYNAPPS_CONFIG_REPO
export ALLMOTION_REPO ALLMOTION_REF
export INSTALL_MAKEFILE

#=============================================
# Targets
#=============================================

.PHONY: all epics-base base asyn autosave devIocStats busy sscan calc stream ad motor allmotion clean

all: ad motor allmotion

# epics-base is the explicit exception: it installs only EPICS Base.
epics-base:
> sh "$(INSTALL_MODULE_FILE)" epics-base

# Shared baseline for every public module target. Keeping the two support
# builds here avoids cycles when autosave or devIocStats is requested directly.
base: epics-base
> sh "$(INSTALL_MODULE_FILE)" autosave
> sh "$(INSTALL_MODULE_FILE)" devIocStats

asyn: base
> sh "$(INSTALL_MODULE_FILE)" asyn

autosave devIocStats: base

busy: asyn autosave
> sh "$(INSTALL_MODULE_FILE)" busy

sscan: base
> sh "$(INSTALL_MODULE_FILE)" sscan

calc: sscan
> sh "$(INSTALL_MODULE_FILE)" calc

stream: asyn calc
> sh "$(INSTALL_MODULE_FILE)" stream

ad: asyn busy sscan calc autosave
> sh "$(INSTALL_MODULE_FILE)" ad

# Includes the StreamDevice/calc stack used by allmotion as well as motor.
motor: stream
> sh "$(INSTALL_MODULE_FILE)" motor

allmotion: stream
> sh "$(INSTALL_MODULE_FILE)" allmotion

clean:
> sh "$(INSTALL_MODULE_FILE)" clean

