# Makefile for the firewallmanager Puppet module
# Build tooling is Regent (alternative Puppet dev kit).
# Publishing uses the Puppet Forge v3 release API.

FORGE_API := https://forgeapi.puppet.com/v3/releases

NAME    := $(shell grep '"name"'    metadata.json | head -1 | sed -E 's/.*: *"([^"]+)".*/\1/')
VERSION := $(shell grep '"version"' metadata.json | head -1 | sed -E 's/.*: *"([^"]+)".*/\1/')
PACK    := pkg/$(NAME)-$(VERSION).tar.gz

# Version bump type: major | minor | patch (default patch)
TYPE ?= patch

.DEFAULT_GOAL := list

.PHONY: list bump pack publish

## list: Show available targets (default)
list:
	@echo "firewallmanager - $(NAME) v$(VERSION)"
	@echo ""
	@echo "Available targets:"
	@grep -E '^## ' $(MAKEFILE_LIST) | sed -E 's/^## /  /'

## bump: Bump version in metadata.json (TYPE=major|minor|patch, default patch)
bump:
	@new=$$(echo "$(VERSION)" | awk -F. -v t="$(TYPE)" '{ \
		maj=$$1; min=$$2; pat=$$3; \
		if (t=="major"){maj++;min=0;pat=0} \
		else if (t=="minor"){min++;pat=0} \
		else if (t=="patch"){pat++} \
		else {print "ERR"; exit} \
		printf "%d.%d.%d", maj, min, pat }'); \
	if [ "$$new" = "ERR" ] || [ -z "$$new" ]; then \
		echo "Invalid TYPE '$(TYPE)' (use major|minor|patch)"; exit 1; fi; \
	sed -i.bak -E 's/("version"[[:space:]]*:[[:space:]]*")[^"]+(")/\1'"$$new"'\2/' metadata.json && rm -f metadata.json.bak; \
	echo "Bumped version: $(VERSION) -> $$new"

## pack: Build the publishing pack (.tar.gz) into pkg/ using Regent
pack:
	regent build --output pkg
	@echo "Built: $(PACK)"

## publish: Push the built pack to Puppet Forge (prompts for API key)
publish:
	@if [ ! -f "$(PACK)" ]; then \
		echo "Pack not found: $(PACK)"; \
		echo "Run 'make pack' first."; \
		exit 1; \
	fi
	@printf "Puppet Forge API key: "; \
	stty -echo; read FORGE_TOKEN; stty echo; echo ""; \
	if [ -z "$$FORGE_TOKEN" ]; then echo "No API key provided. Aborting."; exit 1; fi; \
	echo "Publishing $(PACK) to the Forge..."; \
	HTTP_CODE=$$(curl -sS -o /tmp/forge_publish_resp.json -w '%{http_code}' \
		-X POST "$(FORGE_API)" \
		-H "Authorization: Bearer $$FORGE_TOKEN" \
		-H "Content-Type: application/json" \
		-d "{\"file\": \"$$(base64 < '$(PACK)' | tr -d '\n')\"}"); \
	echo "HTTP $$HTTP_CODE"; cat /tmp/forge_publish_resp.json; echo ""; \
	rm -f /tmp/forge_publish_resp.json; \
	case "$$HTTP_CODE" in 2*) echo "Published $(NAME) v$(VERSION).";; *) echo "Publish failed."; exit 1;; esac
