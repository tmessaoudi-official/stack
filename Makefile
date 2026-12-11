#!make

GLOBAL_STACK_DOCKER_CLI_SERVICE ?=
GLOBAL_STACK_DOCKER_CLI_CONTAINER_COMMAND ?=
GLOBAL_STACK_DOCKER_CLI_EXEC_FLAGS ?=
GLOBAL_STACK_DOCKER_CLI_EXEC ?=
GLOBAL_STACK_DOCKER_CLI ?=
GLOBAL_STACK_DOCKER_CLI_DOT_ENV ?= .env.local
GLOBAL_STACK_DOCKER_CLI_FLAGS ?=

-include ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}
# The -include above is tolerant; this line was not, so every make invocation on
# a clone that has not yet run env-scan printed `sed: can't read .env.local`
# before doing its job. Guard the shell call rather than redirecting its stderr —
# suppression would also hide an .env.local that exists but cannot be read.
export $(shell test -f ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV} && sed 's/=.*//' ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV})

GLOBAL_STACK_DOCKER_CLI_NO_COMPOSE_BAKE ?= ${COMPOSE_BAKE}

default: help

# Prerequisites run in the order written ONLY when make is serial, and this
# Makefile depends on that order: every down-n-* composite lists
# ensure-local-registry before down (a broken registry must leave the stack
# untouched), and down before up. Under -j (MAKEFLAGS=-j4 passes through
# global-stack-make-exec.sh) down could run before ensure fails, or alongside up.
# .NOTPARALLEL (every GNU make) rather than .WAIT (a hard error before 4.4).
# Image builds still run in parallel inside buildx bake.
.NOTPARALLEL:

SERVICES_SHELL := \
	00base 00corentinth-it-tools \
	01axllent-mailpit 01caddy 01epiclabs-docker-oracle-xe-11g \
	01httpd 01localstack-localstack 01mariadb13 01mongo9 \
	01mysql26 01nginx \
	01selenium-standalone-chrome 01selenium-standalone-firefox \
	02fvm 02keycloak-keycloak \
	02mongoclient-mongoclient 02nvm 02phpbrew 02pyenv \
	02rbenv 02rust 02sdkman 02sonarqube \
	03flutter3 03java17-zulu 03java21-zulu 03java27-zulu \
	03node26 03node24 03nodeedge \
	03php8-4 03php8-5 03php8-6 03phpedge \
	03python3 03ruby3 03ruby4 \
	04android 04phpmyadmin 04serverless-framework \
	05edge 05stable

SERVICES_SH := 01postgres19 01redis 01valkey 02dpage-pgadmin4

SERVICES_ALL := $(SERVICES_SHELL) $(SERVICES_SH)

.PHONY: help mkdir-p touch create-paths generate-buildx docker-cli create-buildx-builder check-image-versions check-reserved-ports check-installed check-compose \
	start-local-registry ensure-local-registry build up up-build up-build-force-recreate down \
	down-n-rebuild down-n-rebuild-force-recreate rebuild rebuild-force-recreate \
	down-n-up exec restart health wait-healthy save commit restore log-follow hard-restart destroy soft-restart \
	$(foreach s,$(SERVICES_SHELL),login-$(s)) \
	$(foreach s,$(SERVICES_SH),login-$(s)) \
	$(foreach s,$(SERVICES_ALL),log-$(s) log-follow-$(s) restart-$(s))

# Macro: login with ${GLOBAL_STACK_SHELL} (bash/zsh capable containers)
define login-service-shell
login-$(1):
	$(MAKE) GLOBAL_STACK_DOCKER_CLI_EXEC="exec" GLOBAL_STACK_DOCKER_CLI_SERVICE="$(1)" GLOBAL_STACK_DOCKER_CLI_CONTAINER_COMMAND="$${GLOBAL_STACK_SHELL}" GLOBAL_STACK_DOCKER_CLI="docker compose" GLOBAL_STACK_DOCKER_CLI_FLAGS="--env-file $${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}" docker-cli --silent --ignore-errors --keep-going --warn-undefined-variables
endef

# Macro: login with sh (containers that only have sh, e.g. postgres, redis, pgadmin)
define login-service-sh
login-$(1):
	$(MAKE) GLOBAL_STACK_DOCKER_CLI_EXEC="exec" GLOBAL_STACK_DOCKER_CLI_SERVICE="$(1)" GLOBAL_STACK_DOCKER_CLI_CONTAINER_COMMAND="sh" GLOBAL_STACK_DOCKER_CLI="docker compose" GLOBAL_STACK_DOCKER_CLI_FLAGS="--env-file $${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}" docker-cli --silent --ignore-errors --keep-going --warn-undefined-variables
endef

# Macro: tail logs for a service
define log-service
log-$(1):
	$(MAKE) GLOBAL_STACK_DOCKER_CLI_EXEC="logs" GLOBAL_STACK_DOCKER_CLI_SERVICE="$(1)" GLOBAL_STACK_DOCKER_CLI="docker compose" GLOBAL_STACK_DOCKER_CLI_FLAGS="--env-file $${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}" docker-cli --silent --ignore-errors --keep-going --warn-undefined-variables
endef

# Macro: tail log-follow for a service
define log-follow-service
log-follow-$(1):
	$(MAKE) GLOBAL_STACK_DOCKER_CLI_EXEC="logs --follow" GLOBAL_STACK_DOCKER_CLI_SERVICE="$(1)" GLOBAL_STACK_DOCKER_CLI="docker compose" GLOBAL_STACK_DOCKER_CLI_FLAGS="--env-file $${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}" docker-cli --silent --ignore-errors --keep-going --warn-undefined-variables
endef

# Macro: tail restart for a service
define restart-service
restart-$(1):
	$(MAKE) GLOBAL_STACK_DOCKER_CLI_EXEC="restart" GLOBAL_STACK_DOCKER_CLI_SERVICE="$(1)" GLOBAL_STACK_DOCKER_CLI="docker compose" GLOBAL_STACK_DOCKER_CLI_FLAGS="--env-file $${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}" docker-cli --silent --ignore-errors --keep-going --warn-undefined-variables
endef

# Generate login/log/log-follow/restart targets from service lists
$(foreach s,$(SERVICES_SHELL),$(eval $(call login-service-shell,$(s))))
$(foreach s,$(SERVICES_SH),$(eval $(call login-service-sh,$(s))))
$(foreach s,$(SERVICES_ALL),$(eval $(call log-service,$(s))))
$(foreach s,$(SERVICES_ALL),$(eval $(call log-follow-service,$(s))))
$(foreach s,$(SERVICES_ALL),$(eval $(call restart-service,$(s))))

help:
	@echo "Welcome to the multipurpose dockerized stack\n"
	@echo " --- Version : ${GLOBAL_STACK_VERSION} ---"
	@echo "*********************************************\n"
	@echo "XXXXXXXXXXXXX This stack works only on linux for the moment (i think) !!\n"
	@echo "XXXXXXXXXXXXX This stack uses docker compose v2 !!\n"
	@echo " -- Where you can run multiple projects in multiple containers but in the same stack\n"
	@echo " -- I switch between many projects, so installing the tech stack in my host machine is not really an option \n"
	@echo " -- Same as running different dockerized projects separately where you need to docker-compose up .. docker-compose down ... it's time consuming for me \n"
	@echo " -- And so i created this, where i have all i need in different containers but they communicate together \n"
	@echo " -- *** IMPORTANT base should always be present within DOCKER_COMPOSE in .env or ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV} (many other images are based on it) \n"
	@echo " -- *** IMPORTANT If you are using any node image you should include nvm within DOCKER_COMPOSE in .env or ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV} \n"
	@echo " -- *** IMPORTANT If you are using any php image you should include phpbrew within DOCKER_COMPOSE in .env or ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV} \n"
	@echo " ------ Enough with the introduction ------ \n"
	@echo " ------ How does it work ?? ------ \n"
	@echo " ------ ******** 1 - Install/update the latest versions of docker.io and docker-compose \n"
	@echo " ------ ******** 2 - Copy .env to ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV} \n"
	@echo " ------ ******** 2 ---- .1 - COMPOSE_FILE : choose the docker images you want to use, i have some prepared already ***** WARNING ---- But always leave docker-compose.yaml ***** \n"
	@echo " ------ ******** 2 ---- .* ---- do not leave a ; at the end ! \n"
	@echo " ------ ******** 2 ---- .3 - GLOBAL_STACK_EXPOSED_VIRTUAL_HOSTS : This contains all the virtual hosts that are declared in 'docker/images/01httpd/conf/sites-enabled', format (separated by space) : myhost.local myhost2.local  \n"
	@echo " ------ ******** 2 ---- .* ---- - These virtual hosts should be in you host /etc/hosts also \n"
	@echo " ------ ******** 2 ---- .4 - GIT_USERNAME and GIT_EMAIL : set them so you can use git inside the containers \n"
	@echo " ------ ******** 3 - Copy your ~/.ssh files in docker/config/root/.ssh \n"
	@echo " ------ ******** You are almost done :) \n"
	@echo " ------ ******** 4 - All you projects should go in ./projects , in docker containers you can access them from /projects \n"
	@echo " ------ ******** * - All the virtual hosts declared in 'docker/images/01httpd/conf/sites-enabled' should point to projects that are in /projects (which is ./projects in your host) \n"
	@echo " ------ ******** And you are done :D \n"
	@echo " ------ ******** Now go to a terminal, navigate to where the is (i.e. /home/stack/) and run 'make down-n-rebuild-force-recreate' \n"
	@echo " ------ ******** To kill the stack run 'make down' \n"
	@echo " ------ ******** If you encounter any probléme contact takieddine.messaoudi.official@gmail.com \n"
	@echo " ------ ************************************************************************** \n"
	@echo " ------ ************************************************************************** \n"
	@echo " ------ ************************************************************************** \n"
	@echo " ------ ******** Local files : \n"
	@echo " ------ ******** --- if you want to create another docker compose / Dockerfile or even modifie your makefile without it being tracked by git \n"
	@echo " ------ ******** --- juste name the file local.Makefile or Makefile.local (same for Dockerfile and docker-compose) \n"
	@echo " ------ ******** --- And then put the relative docker-compose file in ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV} COMPOSE_FILE separated by ; \n"
	@echo " ------ ******** Some known problems : \n"
	@echo " ------ ******** Sometimes databaes containers (specifically mysql) does not take the user and pass from the first time \n"
	@echo " ------ ******** Or you won't be able to connect to it from phpmyadmin \n"
	@echo " ------ ******** Solution :  \n"
	@echo " ------ ******** --- Wait for it, give time, if it does not work \n"
	@echo " ------ ******** --- Stop stack \n"
	@echo " ------ ******** --- Delete docker/data/mysql/{version} folder \n"
	@echo " ------ ******** --- Try again until it works \n"
	@echo " ------ ******** Templates \n"
	@echo " ------ ******** --- take a look at ./templates :) \n"
	@echo "  make restart                           # Restart all running containers"
mkdir-p:
	mkdir -p ${GLOBAL_STACK_TARGET_DIR}
touch:
	touch ${GLOBAL_STACK_TARGET_FILE}
# `tools/elapsed` is pre-created HERE, by the host user, before any container starts.
# It is not cosmetic. `down` deletes it (see the `down` recipe), and on the next `up`
# every service appends to it -- including containers that run as ROOT (01postgres19,
# 01mysql26, 01mariadb13, 01mongo9, 02dpage-pgadmin4) via their healthcheck's
# global-stack-base-healthcheck-elapsed.sh. Whichever root container appends first
# CREATES the file as root:root 0644. 00base runs as `developer` and is the only
# service that opens it with `>` (base-start.sh:54 -> print-success.sh:23, mode
# "create"), so it is then denied, dies, and takes the whole stack with it -- every
# service depends on 00base. print-success.sh does `chmod o+w`, but on line 24, one
# line AFTER the write that fails. Observed 2026-09-11: 00base Exited(1),
# "/stack/tools/elapsed: Permission denied", 7 containers blocked behind it.
# Mode 0666, not 0644: the non-root, non-developer containers (seluser, sonarqube)
# append to it too -- which is exactly what print-success.sh's `chmod o+w` intends.
# No `|| true` here: if this chmod fails the file is already root-owned and 00base
# WILL die later, so failing `up` loudly at this line is the better failure.
create-paths::
	touch tools/elapsed
	chmod 0666 tools/elapsed
	$(MAKE) GLOBAL_STACK_TARGET_DIR="tools var/images ${GLOBAL_STACK_AXLLENT_MAILPIT_MP_DATABASE} docker/data/dumps/dpage-pgadmin4 ./docker/registry/certs/ ./docker/registry/data/ ./docker/registry/registry/" mkdir-p --silent --ignore-errors --keep-going --warn-undefined-variables
	$(MAKE) GLOBAL_STACK_TARGET_FILE="${GLOBAL_STACK_SHELL_HISTORY} tools/.gitkeep ./docker/registry/certs/.gitkeep ./docker/registry/data/.gitkeep ./docker/registry/registry/.gitkeep" touch --silent --ignore-errors --keep-going --warn-undefined-variables
generate-buildx:
	rm -rf ${BUILDX_BAKE_FILE} ${COMPOSE_FULL_FILE}
	$(MAKE) GLOBAL_STACK_DOCKER_CLI_EXEC="config" GLOBAL_STACK_DOCKER_CLI_EXEC_FLAGS="--output ${COMPOSE_FULL_FILE}" GLOBAL_STACK_DOCKER_CLI="docker compose" GLOBAL_STACK_DOCKER_CLI_FLAGS="--env-file ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}" docker-cli --silent --ignore-errors --keep-going --warn-undefined-variables
	$(MAKE) GLOBAL_STACK_DOCKER_CLI_EXEC="bake" GLOBAL_STACK_DOCKER_CLI_EXEC_FLAGS="--file ${COMPOSE_FULL_FILE} --print" GLOBAL_STACK_DOCKER_CLI="docker buildx" docker-cli --silent --ignore-errors --keep-going --warn-undefined-variables > ${BUILDX_BAKE_FILE}
	@bash bin/check-bake-targets.sh ${BUILDX_BAKE_FILE}
docker-cli: create-paths
	# @echo ${GLOBAL_STACK_DOCKER_CLI} ${GLOBAL_STACK_DOCKER_CLI_FLAGS} ${GLOBAL_STACK_DOCKER_CLI_EXEC} ${GLOBAL_STACK_DOCKER_CLI_EXEC_FLAGS} ${GLOBAL_STACK_DOCKER_CLI_SERVICE} ${GLOBAL_STACK_DOCKER_CLI_CONTAINER_COMMAND}
	# COMPOSE_BAKE=${GLOBAL_STACK_DOCKER_CLI_NO_COMPOSE_BAKE} 
	${GLOBAL_STACK_DOCKER_CLI} ${GLOBAL_STACK_DOCKER_CLI_FLAGS} ${GLOBAL_STACK_DOCKER_CLI_EXEC} ${GLOBAL_STACK_DOCKER_CLI_EXEC_FLAGS} ${GLOBAL_STACK_DOCKER_CLI_SERVICE} ${GLOBAL_STACK_DOCKER_CLI_CONTAINER_COMMAND}
create-buildx-builder:
	# Best-effort teardown before create: both exit 1 when the builder does not
	# exist, which is the expected state on a fresh machine. `&>` used to hide
	# that by accident -- dash parses it as `&` + redirect, backgrounding the
	# command instead of silencing it, which also raced `rm` against `stop`.
	docker buildx stop docker-buildx-builder >/dev/null 2>&1 || true
	docker buildx rm docker-buildx-builder >/dev/null 2>&1 || true
	docker build --file docker/buildkit/Dockerfile --build-arg GLOBAL_STACK_MOBY_BUILDKIT_VERSION=${GLOBAL_STACK_MOBY_BUILDKIT_VERSION} --build-arg GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS=${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS} --tag custom-moby/buildkit .
	rm -rf ${GLOBAL_STACK_DOCKER_ROOT_PATH}/docker/registry/config.local.json
	[ ! -f ${GLOBAL_STACK_DOCKER_ROOT_PATH}/docker/registry/config.local.json ] && cp ${GLOBAL_STACK_DOCKER_ROOT_PATH}/docker/registry/config.json ${GLOBAL_STACK_DOCKER_ROOT_PATH}/docker/registry/config.local.json || true
	sudo systemctl stop docker
	sudo rm -rf /var/lib/docker/volumes/buildx_buildkit_docker-buildx-builder0_state
	sudo systemctl start docker
	docker buildx create --debug --name docker-buildx-builder --driver docker-container --driver-opt image=custom-moby/buildkit --driver-opt network=host --driver-opt env.BUILDKIT_REGISTRY_CONFIG=${GLOBAL_STACK_DOCKER_ROOT_PATH}/docker/registry/config.local.json --driver-opt env.BUILDKIT_EXTRA_MOUNTS=[/stack/docker/registry/certs/local-global-stack-registry.local.crt:/etc/ssl/certs/local-global-stack-registry.local.crt:ro] --use
	docker buildx inspect --debug --bootstrap
start-local-registry:
	@test -n "${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS}" || { echo "FATAL: GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS is empty — no ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}? Create it first (cp .env ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}, then bin/env-scan.sh). Nothing was changed."; exit 1; }; getent hosts "${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS}" >/dev/null || { echo "FATAL: '${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS}' does not resolve — add '127.0.0.1 ${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS}' to /etc/hosts (templates/tips/docker-local-registry.md). Nothing was changed: no cert, no daemon restart."; exit 1; }
	docker rm -f ${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_NAME} >/dev/null 2>&1 || true
	openssl req -x509 -newkey rsa:4096 -sha256 -days 365 -nodes -keyout ./docker/registry/certs/${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS}.key -out ./docker/registry/certs/${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS}.crt -subj "/CN=${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS}" -addext "subjectAltName=DNS:${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS}"
	sudo cp ./docker/registry/certs/${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS}.crt /usr/local/share/ca-certificates/${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS}.crt
	sudo update-ca-certificates
	sudo mkdir -p /etc/docker/certs.d/${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS}:${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_PORT_5000}
	sudo cp ./docker/registry/certs/${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS}.crt /etc/docker/certs.d/${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS}:${GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_PORT_5000}/ca.crt
	sudo systemctl restart docker
	bash bin/local-registry.sh create
# Idempotent and root-free: starts a stopped registry, creates a missing one from
# the existing cert, waits for /v2/, and FAILS rather than rotate the cert (the
# buildx builder bakes it in — rotation is `make start-local-registry
# create-buildx-builder`). A prerequisite of every target that builds or brings the
# stack up (`up` too: most stack images build FROM the registry), and the FIRST
# prerequisite of every down-n-* composite, so a registry that cannot be healed
# fails before anything is torn down. A registry stopped by anything (soft-restart
# before 2026-11-07, a manual `docker stop`) heals instead of failing the build
# with `connection refused`.
ensure-local-registry:
	@bash bin/local-registry.sh ensure
build: create-paths ensure-local-registry generate-buildx
	# change the order of this in local.Makefile
	#  --no-cache --progress=plain
	@curl -fks --connect-timeout 2 --max-time 5 https://$(GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS):$(GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_PORT_5000)/v2/ >/dev/null 2>&1 \
	  || { echo "FATAL: local registry not answering at https://$(GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS):$(GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_PORT_5000)/v2/ — run 'make ensure-local-registry' (it says why)"; exit 1; }
	@_cert="docker/registry/certs/$(GLOBAL_STACK_DOCKER_LOCAL_REGISTRY_ALIAS).crt"; \
	  [ -f "$$_cert" ] && openssl x509 -noout -checkend 2592000 -in "$$_cert" 2>/dev/null \
	  || { [ -f "$$_cert" ] && echo "WARNING: local registry cert expires within 30 days — run 'make start-local-registry create-buildx-builder' to rotate (the builder bakes the cert in)"; }; true
	@bash bin/check-bake-targets.sh ${BUILDX_BAKE_FILE}
	@echo "=== Building all targets (tagged: push+load, untagged: load only) ==="; \
	_failed_file=$$(mktemp) || { echo "Error: mktemp failed"; exit 1; }; \
	trap "rm -f $$_failed_file" EXIT; \
	jq -r '.group.default.targets[]' ${BUILDX_BAKE_FILE} | while IFS= read -r _target; do \
	  _has_tags=$$(jq -r --arg t "$$_target" '.target[$$t].tags // empty | length > 0' ${BUILDX_BAKE_FILE} 2>/dev/null); \
	  if [ "$$_has_tags" = "true" ]; then \
	    echo "Building + pushing $$_target (tagged)..."; \
	    $(MAKE) \
	      GLOBAL_STACK_DOCKER_CLI="docker buildx" \
	      GLOBAL_STACK_DOCKER_CLI_EXEC="bake" \
	      GLOBAL_STACK_DOCKER_CLI_EXEC_FLAGS="--push --load" \
	      GLOBAL_STACK_DOCKER_CLI_SERVICE="$$_target" \
	      docker-cli --silent --keep-going --warn-undefined-variables \
	      || printf '%s\n' "$$_target" >> "$$_failed_file"; \
	  else \
	    echo "Building $$_target (untagged, load only)..."; \
	    $(MAKE) \
	      GLOBAL_STACK_DOCKER_CLI="docker buildx" \
	      GLOBAL_STACK_DOCKER_CLI_EXEC="bake" \
	      GLOBAL_STACK_DOCKER_CLI_EXEC_FLAGS="--load" \
	      GLOBAL_STACK_DOCKER_CLI_SERVICE="$$_target" \
	      docker-cli --silent --keep-going --warn-undefined-variables \
	      || printf '%s\n' "$$_target" >> "$$_failed_file"; \
	  fi; \
	done; \
	if [ -s "$$_failed_file" ]; then \
	  echo ""; \
	  echo "=== BUILD FAILURES ==="; \
	  cat "$$_failed_file"; \
	  echo "Nothing was brought up. If 'down' ran first (global-stack-start.sh, down-n-rebuild*), the stack is DOWN: 'make up' starts it again on the images already built."; \
	  exit 1; \
	fi; \
	echo "=== Build complete ==="
# ckpt5: non-fatal host-side preflight — warns when a .env image pin has drifted
# from the Dockerfile ARG (built image stale; `up` won't rebuild it). Read-only,
# always exits 0; the `|| true` is a second guard so it can never block `up`.
check-image-versions:
	@bash bin/check-image-versions.sh || true

# Non-fatal host-side preflight of every `up*` target: WARNs when a configured host port
# sits in the kernel's ephemeral range without being in ip_local_reserved_ports — any
# program's outbound socket can then take it as its source port and docker fails with
# "address already in use" (2026-12-11: 01caddy on 41700, 30 services left Created).
# Fix: templates/shell/global-unu-reserved-ports.sh --apply (global-unu.sh runs it).
# Read-only, always exits 0; `|| true` is the second guard, as for check-image-versions.
check-reserved-ports:
	@bash bin/check-reserved-ports.sh || true

# Which .env.local pins are actually INSTALLED (tools/versions markers + artifacts) and what
# each pending one needs (make up / restart / rebuild). Read-only; exits 1 on BROKEN, FAILED
# or CONFLICT. bin/env-installed.sh --help, docs/plans/installed-vs-pinned.plan.md Part 3.
check-installed:
	@bash bin/env-installed.sh

# The compose project must parse before anything is torn down or brought up.
# This is a strict `config -q`: no -i, so a failure stops make. -q keeps the
# resolved project off stdout (without it, `config` prints every env_file value,
# passwords included); compose's own error message can still quote the line it
# failed on. It catches parse errors only (`config` merely WARNS on an unset
# variable). The recipe calls compose itself, not docker-cli: a recipe line gets
# make's exported .env.local just the same (CLAUDE.md § Gotchas, "Create or
# recreate containers ONLY via … make up"), and docker-cli would drag in
# create-paths, whose strict touch/chmod of tools/elapsed fails when a root
# container re-created that file, stopping the composites with a false "does not
# parse" (panel round 5, R5-I1). A prerequisite of `up`; every down-n-* composite
# and soft-restart run it right after ensure-local-registry, before their down
# (panel round 4, R4-I1).
check-compose:
	@test -f "${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}" || { echo "FATAL: ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV} not found — create it first (cp .env ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}, then bin/env-scan.sh). Nothing was changed."; exit 1; }
	@docker compose --env-file "${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}" config -q || { echo "FATAL: the compose project does not parse (compose's error is above) — check COMPOSE_FILE in ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV} (no trailing ';') and the compose files it lists."; exit 1; }

# up (and therefore down-n-up) runs the image-version preflight first,
# and ensure-local-registry: most stack images build FROM the local registry
# (33 of 42 Dockerfiles) and many are tagged with it, so an `up` that has to
# build or pull a missing one needs it running.
# No generate-buildx: up's first line deletes the bake file and `compose up`
# never reads it. Its bake-file check was, by accident, the only thing that made
# `up` fail on an unparseable compose project, and it fired AFTER down-n-up's
# down (panel rounds 3-4): check-compose does that job, strictly, and the
# composites run it before their down.
up: create-paths ensure-local-registry check-compose check-image-versions check-reserved-ports
	rm -rf ${BUILDX_BAKE_FILE} ${COMPOSE_FULL_FILE}
	GLOBAL_STACK_DOCKER_CLI_NO_COMPOSE_BAKE="false" $(MAKE) GLOBAL_STACK_DOCKER_CLI_EXEC="up" GLOBAL_STACK_DOCKER_CLI_EXEC_FLAGS="--remove-orphans --detach" GLOBAL_STACK_DOCKER_CLI="docker compose" GLOBAL_STACK_DOCKER_CLI_FLAGS="--env-file ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}" docker-cli --silent --ignore-errors --keep-going --warn-undefined-variables
up-build: create-paths ensure-local-registry generate-buildx check-reserved-ports
	rm -rf ${BUILDX_BAKE_FILE} ${COMPOSE_FULL_FILE}
	GLOBAL_STACK_DOCKER_CLI_NO_COMPOSE_BAKE="false" $(MAKE) GLOBAL_STACK_DOCKER_CLI_EXEC="up" GLOBAL_STACK_DOCKER_CLI_EXEC_FLAGS="--remove-orphans --detach --build" GLOBAL_STACK_DOCKER_CLI="docker compose" GLOBAL_STACK_DOCKER_CLI_FLAGS="--env-file ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}" docker-cli --silent --ignore-errors --keep-going --warn-undefined-variables
up-build-force-recreate: create-paths ensure-local-registry generate-buildx check-reserved-ports
	rm -rf ${BUILDX_BAKE_FILE} ${COMPOSE_FULL_FILE}
	GLOBAL_STACK_DOCKER_CLI_NO_COMPOSE_BAKE="false" $(MAKE) GLOBAL_STACK_DOCKER_CLI_EXEC="up" GLOBAL_STACK_DOCKER_CLI_EXEC_FLAGS="--remove-orphans --detach --build --force-recreate --always-recreate-deps" GLOBAL_STACK_DOCKER_CLI="docker compose" GLOBAL_STACK_DOCKER_CLI_FLAGS="--env-file ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}" docker-cli --silent --ignore-errors --keep-going --warn-undefined-variables
down:
	rm -rf ${BUILDX_BAKE_FILE} ${COMPOSE_FULL_FILE}
	GLOBAL_STACK_DOCKER_CLI_NO_COMPOSE_BAKE="false" $(MAKE) GLOBAL_STACK_DOCKER_CLI_EXEC="down" GLOBAL_STACK_DOCKER_CLI_EXEC_FLAGS="--remove-orphans" GLOBAL_STACK_DOCKER_CLI="docker compose" GLOBAL_STACK_DOCKER_CLI_FLAGS="--env-file ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}" docker-cli --silent --ignore-errors --keep-going --warn-undefined-variables
	rm -rf tools/successes/*
	rm -rf tools/errors/*
	rm -rf tools/locks/*
	rm -rf tools/elapsed
down-n-rebuild: ensure-local-registry check-compose down build up-build
down-n-rebuild-force-recreate: ensure-local-registry check-compose down build up-build-force-recreate
rebuild: up-build
rebuild-force-recreate: up-build-force-recreate
# remove build from here (if you already built the stack)
down-n-up: ensure-local-registry check-compose down up

exec:
	$(MAKE) GLOBAL_STACK_DOCKER_CLI_EXEC="exec" GLOBAL_STACK_DOCKER_CLI="docker compose" GLOBAL_STACK_DOCKER_CLI_FLAGS="--env-file ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}" docker-cli --silent --ignore-errors --keep-going --warn-undefined-variables

restart:
	$(MAKE) GLOBAL_STACK_DOCKER_CLI_EXEC="restart" GLOBAL_STACK_DOCKER_CLI="docker compose" GLOBAL_STACK_DOCKER_CLI_FLAGS="--env-file ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}" docker-cli --silent --ignore-errors --keep-going --warn-undefined-variables
health:
	@echo "=== Success tokens ===" && ls tools/successes/ 2>/dev/null || echo "(none)"
	@echo "=== Error tokens ===" && ls tools/errors/ 2>/dev/null || echo "(none)"
	@echo "=== Container status ===" && docker compose --env-file ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV} ps --format "table {{.Name}}\t{{.Status}}\t{{.Health}}" 2>/dev/null || true
# A stack that is DOWN used to settle instantly and exit 0: `ps --format
# "{{.Health}}"` prints nothing when no container exists, so the loop below is
# never entered and the errors dir is empty because nothing ever ran. Count the
# containers first — zero is a failure, not a settled stack.
wait-healthy:
	@bash -c '_gs_running="$$(docker compose --env-file ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV} ps -q | wc -l | tr -d " ")"; \
	if [ "$${_gs_running}" -eq 0 ]; then \
		echo "wait-healthy: the stack is not running (0 containers) — nothing to wait for. Run make up first." >&2; \
		exit 1; \
	fi; \
	echo "Waiting for stack to settle..."; \
	while docker compose --env-file ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV} ps --format "{{.Health}}" 2>/dev/null | grep -q starting; do \
		printf "  %s healthy, %s failed — still starting...\n" "$$(ls tools/successes/ 2>/dev/null | wc -l | tr -d " ")" "$$(ls tools/errors/ 2>/dev/null | wc -l | tr -d " ")"; \
		sleep 10; \
	done; \
	printf "Stack settled: %s healthy, %s failed\n" "$$(ls tools/successes/ 2>/dev/null | wc -l | tr -d " ")" "$$(ls tools/errors/ 2>/dev/null | wc -l | tr -d " ")"'
	@if [ "$$(ls tools/errors/ 2>/dev/null | wc -l)" -gt 0 ]; then echo "Failed services:" && ls tools/errors/; exit 1; fi
save:
	docker save $$(docker images --format '{{.Repository}}:{{.Tag}}') -o var/images/stack-${GLOBAL_STACK_VERSION}.tar
commit:
	@test -n "$(CONTAINER_NAME)" || (echo "Error: CONTAINER_NAME is required. Usage: make commit CONTAINER_NAME=<name> REPOSITORY_TAG=<repo:tag>"; exit 1)
	@test -n "$(REPOSITORY_TAG)" || (echo "Error: REPOSITORY_TAG is required. Usage: make commit CONTAINER_NAME=<name> REPOSITORY_TAG=<repo:tag>"; exit 1)
	docker commit ${CONTAINER_NAME} ${REPOSITORY_TAG}
restore:
	docker load -i var/images/stack-${GLOBAL_STACK_VERSION}.tar
log-follow:
	$(MAKE) GLOBAL_STACK_DOCKER_CLI_EXEC="logs --follow" GLOBAL_STACK_DOCKER_CLI="docker compose" GLOBAL_STACK_DOCKER_CLI_FLAGS="--env-file ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}" docker-cli --silent --ignore-errors --keep-going --warn-undefined-variables
hard-restart: destroy
	$(MAKE) start-local-registry --silent --ignore-errors --keep-going --warn-undefined-variables
	$(MAKE) create-buildx-builder --silent --ignore-errors --keep-going --warn-undefined-variables
	$(MAKE) build --silent --ignore-errors --keep-going --warn-undefined-variables
	$(MAKE) up --silent --ignore-errors --keep-going --warn-undefined-variables
# soft-restart stops only the containers that mount the tools path — all its
# `sudo rm -rf ./tools` needs. Until 2026-11-07 it borrowed hard-restart's host-wide
# `docker ps -q | xargs -r docker stop` (664b215, which exists for hard-restart's
# prune), stopped the local registry with it and never started it again: the stack
# came up on the local images and the next build failed with `connection refused`.
# An EMPTY tools path (no .env.local) would make that filter match nothing and
# leave the holders running under the rm, so it is refused first.
# ensure-local-registry runs before `down`, without --ignore-errors: it heals a
# registry stopped by anything else, and a registry it cannot heal stops the
# restart with the stack still up (inside the -i `up` below it would be swallowed).
soft-restart:
	@test -d ./var/tools || { echo "FATAL: var/tools/ is missing — cannot proceed with soft-restart. var/tools is a manual snapshot of a healthy tools/ tree: take one with 'cp -R tools var/tools' while the stack is up. (make save/restore act on var/images, not var/tools.)"; exit 1; }
	@test -n "${GLOBAL_STACK_DOCKER_TOOLS_PATH}" || { echo "FATAL: GLOBAL_STACK_DOCKER_TOOLS_PATH is empty (no ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}?) — soft-restart cannot tell which containers hold tools/, so it will not remove it."; exit 1; }
	$(MAKE) ensure-local-registry --silent --warn-undefined-variables
	$(MAKE) check-compose --silent --warn-undefined-variables
	$(MAKE) down --silent --ignore-errors --keep-going --warn-undefined-variables
	docker ps -q --filter volume=${GLOBAL_STACK_DOCKER_TOOLS_PATH} | xargs -r docker stop
	sudo rm -rf ./tools
	cp -R ./var/tools/ ./tools
	$(MAKE) up --silent --ignore-errors --keep-going --warn-undefined-variables
# destroy is the teardown half of hard-restart, and DESTRUCTIVE on its own: it removes
# the stack's images and volumes, stops every container on the host, prunes docker
# machine-wide, wipes tools/ and the registry data and certs, and leaves the stack
# DOWN (hard-restart then makes a new cert, rebuilds and starts it).
# The env backups are purged BEFORE env-scan, so the copy env-scan makes before it
# writes .env.local survives as the rollback (ruling 2026-11-29). Keep comments out
# of the recipe body: bin/tests/local-registry.test.sh reads it up to the first
# line that does not start with a tab.
destroy:
	@test -d var/tools || { echo "FATAL: var/tools/ is missing — cannot proceed with destroy / hard-restart. var/tools is a manual snapshot of a healthy tools/ tree: take one with 'cp -R tools var/tools' while the stack is up. (make save/restore act on var/images, not var/tools.)"; exit 1; }
	$(MAKE) GLOBAL_STACK_DOCKER_CLI_EXEC="down" GLOBAL_STACK_DOCKER_CLI_EXEC_FLAGS="--rmi all --volumes --remove-orphans" GLOBAL_STACK_DOCKER_CLI="docker compose" GLOBAL_STACK_DOCKER_CLI_FLAGS="--env-file ${GLOBAL_STACK_DOCKER_CLI_DOT_ENV}" docker-cli --silent --ignore-errors --keep-going --warn-undefined-variables
	docker ps -q | xargs -r docker stop
	docker system prune -a -f --volumes
	yes y | docker-reclaim-disk-space-script.sh || echo 'script does not exist'
	rm -rf ./.env.bak.* ./.env.local.bak.*
	bin/env-scan.sh --yes
	yes y | global-unu.sh || echo 'script does not exit'
	sudo rm -rf ./tools ./docker/registry/data ./docker/registry/certs
	cp -R ./var/tools/ ./tools
	$(MAKE) create-paths --silent --ignore-errors --keep-going --warn-undefined-variables

-include local.Makefile
