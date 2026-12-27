SHELL := /bin/bash
.SHELLFLAGS := -euo pipefail -c

magic: clean build dist
	echo magic done

clean:
	# Remove old build
	rm -rf ./dist/
	# Ensure target directories exist
	mkdir -p ./dist/.ai-files
	mkdir -p ./dist/.ai-files/skills/
	mkdir -p ./dist/.ai-files/commands/
	mkdir -p ./dist/.ai-files/dotkilo/commands
	# claude supports resolving symlinks, only one source
	mkdir -p ./dist/.ai-files/dotclaude/commands
	# opencode support
	mkdir -p ./dist/.ai-files/dotopencode/commands
	# agents support
	mkdir -p ./dist/.ai-files/dotagents/commands
	mkdir -p ./dist/.ai-files/dotagents/agents
	# Create empty skills directories (will be populated with individual symlinks later)
	# dotclaude/skills is populated by publish-spec-kit-claude
	mkdir -p dist/.ai-files/dotkilo/skills
	mkdir -p dist/.ai-files/dotclaude/skills
	mkdir -p dist/.ai-files/dotopencode/skills
	mkdir -p dist/.ai-files/dotagents/skills
	# create symlinks from hidden names to visible directories (relative symlinks)
	ln -sfn .ai-files/dotkilo dist/.kilo
	ln -sfn .ai-files/dotclaude dist/.claude
	ln -sfn .ai-files/dotspecify dist/.specify
	ln -sfn .ai-files/dotopencode dist/.opencode
	ln -sfn .ai-files/dotagents dist/.agents
	# ai-files repo uses own dist
	ln -sfn dist/.kilo .kilo
	ln -sfn dist/.claude   .claude
	ln -sfn dist/.opencode .opencode
	ln -sfn dist/.agents .agents
relink-from-dist:
	# create symlinks from hidden names to visible directories (relative symlinks)
	ln -sfn .ai-files/dotkilo dist/.kilo
	ln -sfn .ai-files/dotclaude dist/.claude
	ln -sfn .ai-files/dotspecify dist/.specify
	ln -sfn .ai-files/dotopencode dist/.opencode
	ln -sfn .ai-files/dotagents dist/.agents
	# ai-files repo uses own dist
	ln -sfn dist/.kilo .kilo
	ln -sfn dist/.claude   .claude
	ln -sfn dist/.opencode .opencode
	ln -sfn dist/.agents .agents


# Normalize ag-kit agents for Opencode (tools string → valid frontmatter).
# Idempotent; also heals vendor/ after `gilt overlay`. See scripts/normalize-ag-kit-agents.py.
normalize-ag-kit-agents:
	@if [ -f scripts/normalize-ag-kit-agents.py ]; then \
		python3 scripts/normalize-ag-kit-agents.py; \
	else \
		echo "normalize-ag-kit-agents: script not found, skipping"; \
	fi

# Convenience: overlay + normalize in one step
gilt-overlay:
	gilt overlay
	@$(MAKE) --no-print-directory normalize-ag-kit-agents

prepare-dist: publish-spec-kit publish-commands publish-memory-bank publish-prompts
	mkdir -p ./dist/.ai-files
	@if [ -d "plugins" ]; then \
		cp -r plugins ./dist/.ai-files/; \
	fi
	@echo "Copying and linking plugin files..."
	# unified stub for AGENTS.md
	cp AGENTS.md ./dist/
	# redirector for claude code to use AGENTS.md
	cp CLAUDE.md ./dist/
	# instructions for more efficient tools using
	@if [ -f "COMMON_CODE_TASKS.md" ]; then \
		cp COMMON_CODE_TASKS.md ./dist/.ai-files/; \
	fi
	# clause specific configs
	@if [ -d "config/claude" ]; then \
		mkdir -p ./dist/.ai-files/dotclaude && cp -r config/claude/* ./dist/.ai-files/dotclaude/; \
	fi
	# opencode specific configs. config/opencode/oh-my-opencode/ is machine-global
	# (deployed by `make config-opencode`) and is NOT rendered into repos; only its
	# project/ subtree is, so per-repo .opencode/oh-my-opencode-slim/ prompt
	# overrides reach client repos (OMO reads them nearest-first).
	@if [ -d "config/opencode" ]; then \
		cp -r config/opencode/* ./dist/.ai-files/dotopencode/; \
		rm -rf ./dist/.ai-files/dotopencode/oh-my-opencode; \
		if [ -d "config/opencode/oh-my-opencode/project" ]; then \
			cp -r config/opencode/oh-my-opencode/project/. ./dist/.ai-files/dotopencode/; \
		fi; \
	fi
	# Default-activated agents: own top-level agents/*.md staged into dotagents/agents.
	# Linked by default into .claude/, .kilo/ and .agents/ — NOT .opencode, which gets
	# its OMO agent roster from oh-my-opencode itself. Vendored ag-kit/ agents remain
	# opt-in via 'ai-files agent enable <name>'.
	@if [ -d "agents" ]; then \
		mkdir -p ./dist/.ai-files/dotagents/agents && cp agents/*.md ./dist/.ai-files/dotagents/agents/; \
	fi
	@if [ -d "rules" ]; then \
		cp -r rules ./dist/.ai-files/; \
	fi
	# unified skills
	@if [ -d "skills" ]; then \
		cp -r skills ./dist/.ai-files/; \
	fi
	# vendor skills
	if [ -d vendor/skills ]; then \
		cp -r vendor/skills/* ./dist/.ai-files/skills/; \
	fi
	# vendor agents
	if [ -d vendor/agents ]; then \
		mkdir -p ./dist/.ai-files/agents && \
		cp -r vendor/agents/* ./dist/.ai-files/agents/; \
	fi
	# own agents (normalized together with vendor agents below)
	if [ -d agents ]; then \
		mkdir -p ./dist/.ai-files/agents && \
		cp agents/*.md ./dist/.ai-files/agents/; \
	fi
	# ag-kit ships Claude-style tools/model/skills strings invalid for Opencode — normalize after copy
	@$(MAKE) --no-print-directory normalize-ag-kit-agents 2>/dev/null || python3 scripts/normalize-ag-kit-agents.py 2>/dev/null || true
	# Makefile for dist operations
	cp Makefile.dist ./dist/Makefile
	# gitignore for dist
	cp dotignore.local.dist ./dist/dotignore.local
	# roaming files list for worktree setup
	@echo "Creating roaming-files.txt..."
	@echo ".mcp.json" > ./dist/.ai-files/roaming-files.txt
	@echo "AGENTS.md" >> ./dist/.ai-files/roaming-files.txt
	@echo "CLAUDE.md" >> ./dist/.ai-files/roaming-files.txt
	# Build metadata: git snapshot + dist creation timestamp (read by `ai-files --version`)
	@echo "Generating .ai-files/VERSION ..."
	@printf 'VERSION=%s\nCOMMIT=%s\nBRANCH=%s\nBUILD_DATE=%s\n' \
		"$$(git describe --tags --always --dirty 2>/dev/null || echo unknown)" \
		"$$(git rev-parse --short=7 HEAD 2>/dev/null || echo unknown)" \
		"$$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)" \
		"$$(date -u +%Y-%m-%dT%H:%M:%SZ)" > ./dist/.ai-files/VERSION

prepare-claude:
	@mkdir -p ./dist/.ai-files/dotclaude/commands
	@find ./dist/.ai-files/commands -type f -name '*.md' -exec sh -c '\
		for f do \
			ln -sfr "$$f" "./dist/.ai-files/dotclaude/commands/$$(basename "$$f")"; \
		done \
	' sh {} +
	@echo "✅ Created symlinks to ./dist/.ai-files/dotclaude/commands/"
	# speckit commands are available as a skills
	@find ./dist/.ai-files/dotclaude/commands -type l -name 'speckit*.md' -delete
	@echo "✅ Removed speckit command symlinks (available as skills)"

build: prepare-dist prepare-claude _link-dot-dir-skills create-default-symlinks
	echo build completed

# Helper: Read default skills from YAML, output space-separated list
# Entries are bare names for own skills, namespace/skill for vendored ones
get-default-skills:
	@if [ ! -f "default_skills.yaml" ]; then \
		echo "" >&2; \
		exit 1; \
	fi
	@if command -v yq >/dev/null 2>&1; then \
		yq eval '.default_skills[]' default_skills.yaml 2>/dev/null | tr '\n' ' ' | sed 's/ *$$//'; \
	else \
		grep -E '^\s+-\s+[a-zA-Z0-9_/.-]+' default_skills.yaml 2>/dev/null | \
			sed 's/^\s*-\s*//' | tr '\n' ' ' | sed 's/ *$$//'; \
	fi

# Shared skill resolver: turns default_skills.yaml entries into link:src pairs.
#   bare 'foo'   -> 'foo:foo'      (own skill, keeps bare name)
#   'ns/foo'     -> 'foo:ns/foo', or 'foo-ns:ns/foo' when the bare name collides
# Collisions are computed over the full inventory (own depth-1 + vendor depth-2
# dirs containing SKILL.md), so link names never depend on which entries are listed.
define RESOLVE_SKILLS
resolve_skills() { \
	local root="$$1"; \
	local colliding; \
	colliding=$$(cd "$$root" && find . -mindepth 2 -maxdepth 3 -name SKILL.md \
		| sed 's|^\./||; s|/SKILL.md$$||' | awk -F/ '{print $$NF}' | sort | uniq -d); \
	for e in $$2; do \
		case "$$e" in \
			*/*) ns="$${e%%/*}"; name="$${e##*/}";; \
			*) ns=""; name="$$e";; \
		esac; \
		link="$$name"; \
		if [ -n "$$ns" ] && echo "$$colliding" | grep -qx "$$name"; then \
			link="$$name-$$ns"; \
		fi; \
		if [ -e "$$root/$$e" ]; then echo "$$link:$$e"; fi; \
	done; \
}
all_skill_entries() { \
	cd "$$1" && find . -mindepth 2 -maxdepth 3 -name SKILL.md \
		| sed 's|^\./||; s|/SKILL.md$$||'; \
}
endef
export RESOLVE_SKILLS

# Populate dotkilo/skills/, dotopencode/skills/ and dotagents/skills/ with individual symlinks
# to dist/.ai-files/skills/ (own skills and vendored ns/skill), filtered by default_skills.yaml
_link-dot-dir-skills:
	@echo "Linking skills to dotkilo/skills/, dotopencode/skills/ and dotagents/skills/..."
	@eval "$$RESOLVE_SKILLS"; \
	DEFAULT_SKILLS=$$(make --no-print-directory get-default-skills 2>/dev/null); \
	if [ -z "$$DEFAULT_SKILLS" ]; then \
		echo "  ⚠️  No default_skills.yaml, using all skills"; \
		DEFAULT_SKILLS=$$(all_skill_entries dist/.ai-files/skills); \
	fi; \
	for pair in $$(resolve_skills dist/.ai-files/skills "$$DEFAULT_SKILLS"); do \
		link="$${pair%%:*}"; src="$${pair#*:}"; \
		for dir in dotkilo dotopencode dotagents; do \
			ln -sfr "dist/.ai-files/skills/$$src" "dist/.ai-files/$$dir/skills/$$link" 2>/dev/null; \
		done; \
	done; \
	echo "  ✅ dot dirs skills populated"

# Create symlinks with default skills filter
# Runs create-symlinks first, then removes skills not in default_skills.yaml
create-default-symlinks:
	@echo "Creating symlinks with default skills filter..."
	@$(MAKE) --no-print-directory create-symlinks
	@echo "Filtering to default skills only..."
	@DEFAULT_SKILLS=$$(make --no-print-directory get-default-skills 2>/dev/null); \
	if [ -z "$$DEFAULT_SKILLS" ]; then \
		echo "  ⚠️  No default skills configured, keeping all skills"; \
	else \
		echo "  Keeping: $$DEFAULT_SKILLS"; \
		KEEP=$$(eval "$$RESOLVE_SKILLS"; \
			resolve_skills dist/.ai-files/skills "$$DEFAULT_SKILLS" | cut -d: -f1); \
		for d in dist/.claude/skills dist/.kilo/skills dist/.opencode/skills dist/.agents/skills; do \
			cd "$$d" && \
			for item in *; do \
				if [ "$$item" != "*" ] && [ -e "$$item" ]; then \
					if ! echo "$$KEEP" | grep -qx "$$item"; then \
						rm -rf "$$item" 2>/dev/null; \
					fi; \
				fi; \
			done; \
			cd - >/dev/null; \
		done; \
		echo "  ✅ Filtered to default skills"; \
	fi

create-symlinks:
	@echo "Creating .claude/, .kilo/, .opencode, and .agents directories with symlinks..."
	# Create directories (remove symlinks if they exist)
	@if [ -L "dist/.claude" ]; then rm "dist/.claude"; fi
	@if [ -L "dist/.kilo" ]; then rm "dist/.kilo"; fi
	@if [ -L "dist/.specify" ]; then rm "dist/.specify"; fi
	@if [ -L "dist/.opencode" ]; then rm "dist/.opencode"; fi
	@if [ -L "dist/.agents" ]; then rm "dist/.agents"; fi
	@mkdir -p dist/.claude/commands dist/.claude/skills dist/.claude/agents
	@mkdir -p dist/.kilo/commands dist/.kilo/skills dist/.kilo/agents dist/.kilo/rules
	@mkdir -p dist/.opencode/commands dist/.opencode/skills dist/.opencode/agents dist/.opencode/rules
	@mkdir -p dist/.agents/commands dist/.agents/skills dist/.agents/agents dist/.agents/rules
	# Create file-level symlinks for .claude/commands/
	@if [ -d "dist/.ai-files/commands" ]; then \
		find dist/.ai-files/commands -type f -name '*.md' -exec sh -c '\
			for f do \
				base=$$(basename "$$f"); \
				ln -sfr "$$f" "dist/.claude/commands/$$base"; \
			done \
		' sh {} +; \
	fi
	# Link ALL skills (own + vendored ns/skill with conflict suffixes) into every
	# agent skills dir; create-default-symlinks trims this to the default list
	@if [ -d "dist/.ai-files/skills" ]; then \
		eval "$$RESOLVE_SKILLS"; \
		for pair in $$(resolve_skills dist/.ai-files/skills "$$(all_skill_entries dist/.ai-files/skills)"); do \
			link="$${pair%%:*}"; src="$${pair#*:}"; \
			for d in dist/.claude/skills dist/.kilo/skills dist/.opencode/skills dist/.agents/skills; do \
				ln -sfr "dist/.ai-files/skills/$$src" "$$d/$$link"; \
			done; \
		done; \
	fi
	# Same for .kilo/
	@if [ -d "dist/.ai-files/commands" ]; then \
		find dist/.ai-files/commands -type f -name '*.md' -exec sh -c '\
			for f do \
				base=$$(basename "$$f"); \
				ln -sfr "$$f" "dist/.kilo/commands/$$base"; \
			done \
		' sh {} +; \
	fi
	# Agents are opt-in — NOT linked by default; activate with: ai-files agent enable <name>
	@if [ -d "dist/.ai-files/rules" ]; then \
		find dist/.ai-files/rules -mindepth 1 -maxdepth 1 -exec sh -c '\
			for f do \
				base=$$(basename "$$f"); \
				ln -sfr "$$f" "dist/.kilo/rules/$$base"; \
			done \
		' sh {} +; \
	fi
	# Link everything from dist/.ai-files/dotclaude/ to dist/.claude/ (except commands and hooks, handled separately)
	# settings.local.json is copied (not symlinked) so it stays a self-contained, locally-editable file
	@if [ -d "dist/.ai-files/dotclaude" ]; then \
		find dist/.ai-files/dotclaude -mindepth 1 -maxdepth 1 ! -name "commands" ! -name "hooks" ! -name "settings.local.json" -exec sh -c '\
			for f do \
				base=$$(basename "$$f"); \
				if [ -L "dist/.claude/$$base" ]; then \
					rm "dist/.claude/$$base"; \
				fi; \
				ln -sfr "$$f" "dist/.claude/$$base"; \
			done \
		' sh {} +; \
	fi
	@rm -f dist/.claude/settings.local.json
	@cp -f dist/.ai-files/dotclaude/settings.local.json dist/.claude/settings.local.json
	# Link individual files from hooks/ directory
	@if [ -d "dist/.ai-files/dotclaude/hooks" ]; then \
		mkdir -p dist/.claude/hooks; \
		find dist/.ai-files/dotclaude/hooks -mindepth 1 -maxdepth 1 -type f -exec sh -c '\
			for f do \
				base=$$(basename "$$f"); \
				ln -sfr "$$f" "dist/.claude/hooks/$$base"; \
			done \
		' sh {} +; \
	fi
	# Link everything from dist/.ai-files/dotclaude/skills/ to dist/.claude/skills/
	@if [ -d "dist/.ai-files/dotclaude/skills" ]; then \
		find dist/.ai-files/dotclaude/skills -mindepth 1 -maxdepth 1 -exec sh -c '\
			for f do \
				base=$$(basename "$$f"); \
				if [ -e "dist/.claude/skills/$$base" ]; then \
					rm -rf "dist/.claude/skills/$$base"; \
				fi; \
				ln -sfr "$$f" "dist/.claude/skills/$$base"; \
			done \
		' sh {} +; \
	fi
	# Agents are opt-in — NOT linked by default; activate with: ai-files agent enable <name>
	# Same for .opencode/
	@if [ -d "dist/.ai-files/commands" ]; then \
		find dist/.ai-files/commands -type f -name '*.md' -exec sh -c '\
			for f do \
				base=$$(basename "$$f"); \
				ln -sfr "$$f" "dist/.opencode/commands/$$base"; \
			done \
		' sh {} +; \
	fi
	# Agents are opt-in — NOT linked by default; activate with: ai-files agent enable <name>
	@if [ -d "dist/.ai-files/rules" ]; then \
		find dist/.ai-files/rules -mindepth 1 -maxdepth 1 -exec sh -c '\
			for f do \
				base=$$(basename "$$f"); \
				ln -sfr "$$f" "dist/.opencode/rules/$$base"; \
			done \
		' sh {} +; \
	fi
	# Link everything from dist/.ai-files/dotopencode/ to dist/.opencode/
	# SKIP when dist/.opencode is itself a symlink to dotopencode (the normal
	# state): linking through the symlink would create self-referential links
	# INSIDE dotopencode, which then propagate to client repos via `files`.
	@if [ -d "dist/.ai-files/dotopencode" ] && [ ! -L "dist/.opencode" ]; then \
		find dist/.ai-files/dotopencode -mindepth 1 -maxdepth 1 ! -name "skills" ! -name "commands" ! -name "rules" ! -name "agents" -exec sh -c '\
			for f do \
				base=$$(basename "$$f"); \
				ln -sfrn "$$f" "dist/.opencode/$$base"; \
			done \
		' sh {} +; \
	fi
	# Same for .agents/
	@if [ -d "dist/.ai-files/commands" ]; then \
		find dist/.ai-files/commands -type f -name '*.md' -exec sh -c '\
			for f do \
				base=$$(basename "$$f"); \
				ln -sfr "$$f" "dist/.agents/commands/$$base"; \
			done \
		' sh {} +; \
	fi
	# Agents are opt-in — NOT linked by default; activate with: ai-files agent enable <name>
	@if [ -d "dist/.ai-files/rules" ]; then \
		find dist/.ai-files/rules -mindepth 1 -maxdepth 1 -exec sh -c '\
			for f do \
				base=$$(basename "$$f"); \
				ln -sfr "$$f" "dist/.agents/rules/$$base"; \
			done \
		' sh {} +; \
	fi
	# Default-activate own agents (staged in dotagents/agents by prepare-dist) into
	# .claude/, .kilo/ and .agents/ — .opencode excluded (OMO ships its own copies).
	@if [ -d "dist/.ai-files/dotagents/agents" ]; then \
		find dist/.ai-files/dotagents/agents -mindepth 1 -maxdepth 1 -name '*.md' -exec sh -c '\
			for f do \
				base=$$(basename "$$f"); \
				for d in dist/.claude/agents dist/.kilo/agents dist/.agents/agents; do \
					ln -sfr "$$f" "$$d/$$base"; \
				done \
			done \
		' sh {} +; \
	fi
	# Link everything from dist/.ai-files/dotagents/ to dist/.agents/
	@if [ -d "dist/.ai-files/dotagents" ]; then \
		find dist/.ai-files/dotagents -mindepth 1 -maxdepth 1 ! -name "skills" ! -name "commands" ! -name "rules" ! -name "agents" -exec sh -c '\
			for f do \
				base=$$(basename "$$f"); \
				ln -sfr "$$f" "dist/.agents/$$base"; \
			done \
		' sh {} +; \
	fi
	@ln -sfn dist/.kilo .kilo
	@ln -sfn dist/.claude .claude
	@ln -sfn dist/.opencode .opencode
	@ln -sfn dist/.agents .agents
	@ln -sfn dist/.specify .specify
	# Recreate dist/.specify symlink (removed at start of create-symlinks)
	@ln -sfn .ai-files/dotspecify dist/.specify
	@echo "✅ Symlinks created"

publish-prompts:
	mkdir -p ./dist/.ai-files/prompts
	@if [ -d "prompts" ]; then cp -r ./prompts/ ./dist/.ai-files/; fi


adr-toc: adr-graph
	adr generate toc > ./docs/architecture/decisions/README.md
	@echo "## Architecture Decision Graph\n\n![Architecture Decision Graph](graph.svg)\n" >> ./docs/architecture/decisions/README.md
adr-graph:
	adr generate graph > ./docs/architecture/decisions/graph.dot
	dot -Tsvg ./docs/architecture/decisions/graph.dot -o ./docs/architecture/decisions/graph.svg

publish-spec-kit-kilo:
	@echo "Creating symlinks for kilocode commands..."
	@mkdir -p ./dist/.ai-files/dotkilo/commands; \
	find ./dist/.ai-files/commands/speckit -type f -name '*.md' -exec sh -c '\
		for f do \
			ln -sfr "$$f" "./dist/.ai-files/dotkilo/commands/$$(basename "$$f")"; \
		done \
	' sh {} +; \
	echo "✅ Successfully created symlinks to ./dist/.ai-files/dotkilo/commands/"

publish-commands-kilo:
	@echo "Creating symlinks for non-speckit commands to kilocode..."
	@mkdir -p ./dist/.ai-files/dotkilo/commands; \
	find ./dist/.ai-files/commands -maxdepth 1 -type f -name '*.md' -exec sh -c '\
		for f do \
			ln -sfr "$$f" "./dist/.ai-files/dotkilo/commands/$$(basename "$$f")"; \
		done \
	' sh {} +; \
	echo "✅ Successfully created symlinks to ./dist/.ai-files/dotkilo/commands/"

publish-spec-kit-claude:
	@echo "Initializing claude skills using specify CLI..."
	@TEMP_DIR=$$(mktemp -d); \
	echo "Created temporary directory: $$TEMP_DIR"; \
	cd "$$TEMP_DIR" && \
	specify init . --integration claude --script sh --non-interactive --ignore-agent-tools; \
	if [ $$? -ne 0 ]; then \
		echo "Error: Failed to run specify init"; \
		rm -rf "$$TEMP_DIR"; \
		exit 1; \
	fi; \
	cd - >/dev/null; \
	echo "Preparing destination..."; \
	mkdir -p ./dist/.ai-files/dotclaude; \
	if [ -L ./dist/.ai-files/dotclaude/skills ]; then \
		echo "Removing existing skills symlink..."; \
		rm ./dist/.ai-files/dotclaude/skills; \
	fi; \
	if [ -d ./dist/.ai-files/dotclaude/skills ]; then \
		echo "Removing existing skills directory..."; \
		rm -rf ./dist/.ai-files/dotclaude/skills; \
	fi; \
	echo "Copying .claude/skills/ to ./dist/.ai-files/dotclaude/skills/..."; \
	cp -r "$$TEMP_DIR/.claude/skills" ./dist/.ai-files/dotclaude/skills; \
	if [ $$? -ne 0 ]; then \
		echo "Error: Failed to copy skills directory"; \
		rm -rf "$$TEMP_DIR"; \
		exit 1; \
	fi; \
	rm -rf "$$TEMP_DIR"; \
	echo "✅ Successfully initialized .claude/skills/ templates to ./dist/.ai-files/dotclaude/skills/"

publish-spec-kit: publish-spec-kit-templates publish-spec-kit-kilo publish-spec-kit-claude
	@echo ""
	@echo "🎉 All spec-kit templates have been successfully processed!"
	@echo "📦 Summary:"
	@echo "   • .kilo/ commands linked to ./dist/.ai-files/dotkilo/"
	@echo "   • .claude/ skills initialized to ./dist/.ai-files/dotclaude/"
	@echo "   • .specify/ templates initialized to ./dist/.ai-files/dotspecify/"
	@echo ""
	@echo "✨ All spec-kit templates are now ready for use!"

publish-commands-source:
	@echo "Copying commands source to dist..."
	@mkdir -p ./dist/.ai-files
	@if [ -d "commands" ]; then cp -r commands ./dist/.ai-files/; fi
	@chmod +x ./dist/.ai-files/dotspecify/scripts/bash/*.sh
	@echo "✅ Commands source copied to ./dist/.ai-files/commands/"

publish-commands: publish-commands-source publish-commands-kilo
	@echo ""
	@echo "🎉 All non-speckit commands have been successfully linked!"
	@echo "📦 Summary:"
	@echo "   • workout commands linked to ./dist/.ai-files/dotkilo/commands/"
	@echo "   • pr-review, resolve-merge-conflicts also linked"
	@echo ""
	@echo "✨ All agents now have access to workout and other custom commands!"

upgrade-spec-kit-cli:
	@if command -v specify >/dev/null 2>&1; then \
		echo "Updating specify-cli..."; \
		pipx upgrade specify-cli; \
	else \
		echo "specify-cli not found — installing..."; \
		$(MAKE) --no-print-directory install-spec-kit; \
	fi

publish-spec-kit-templates:
	@echo "Initializing spec-kit templates using specify CLI..."
	@TEMP_DIR=$$(mktemp -d); \
	echo "Created temporary directory: $$TEMP_DIR"; \
	cd "$$TEMP_DIR" && \
	specify init . --integration generic --integration-options="--commands-dir .ai-files/commands/" --script sh --non-interactive --ignore-agent-tools; \
	if [ $$? -ne 0 ]; then \
		echo "Error: Failed to run specify init"; \
		rm -rf "$$TEMP_DIR"; \
		exit 1; \
	fi; \
	cd - >/dev/null; \
	echo "Preparing destination..."; \
	mkdir -p ./dist/.ai-files; \
	if [ -L ./dist/.ai-files/dotspecify ]; then \
		echo "Removing existing dotspecify symlink..."; \
		rm ./dist/.ai-files/dotspecify; \
	fi; \
	if [ -d ./dist/.ai-files/dotspecify ]; then \
		echo "Removing existing dotspecify directory..."; \
		rm -rf ./dist/.ai-files/dotspecify; \
	fi; \
	echo "Copying .specify/ to ./dist/.ai-files/dotspecify/..."; \
	cp -r "$$TEMP_DIR/.specify" ./dist/.ai-files/dotspecify; \
	if [ $$? -ne 0 ]; then \
		echo "Error: Failed to copy .specify directory"; \
		rm -rf "$$TEMP_DIR"; \
		exit 1; \
	fi; \
	mkdir -p ./dist/.ai-files/commands/speckit; \
	cp -r $$TEMP_DIR/.ai-files/commands/* ./dist/.ai-files/commands/speckit/; \
	rm -rf "$$TEMP_DIR"; \
	echo "✅ Successfully initialized .specify/ templates to ./dist/.ai-files/dotspecify/"

update-memory-bank:
	@echo "Downloading memory bank from kilo.ai..."
	@mkdir -p rules
	@curl -s -o "prompts/memory-bank-instructions.md" "https://kilo.ai/docs/downloads/memory-bank.md"
	@if [ $$? -ne 0 ]; then \
		echo "Error: Failed to download memory bank file"; \
		exit 1; \
	fi
	@echo "Processing memory bank file..."
	@sed -i 's/\.kilo\/rules\//\.ai-files\//g' "prompts/memory-bank-instructions.md"
	@sed -i 's/Kilo Code/AI FILES/g' "prompts/memory-bank-instructions.md"
	@echo "✅ Memory bank successfully downloaded and updated to prompts/memory-bank-instructions.md"

publish-memory-bank:
	@echo "Publishing memory bank instructions to all agents..."
	@if [ ! -f "prompts/memory-bank-instructions.md" ]; then \
		echo "Error: Memory bank file not found. Run 'make update-memory-bank' first."; \
		exit 1; \
	fi
	@echo "Creating memory bank directories for each agent..."
	@mkdir -p ./dist/.ai-files/dotkilo/rules/memory-bank
	@mkdir -p ./dist/.ai-files/dotopencode/rules/memory-bank
	@mkdir -p ./dist/.ai-files/dotagents/rules/memory-bank
	@echo "Copying memory bank instructions to agent directories..."
	@cp "prompts/memory-bank-instructions.md" "./dist/.ai-files/dotkilo/rules/memory-bank/"
	@cp "prompts/memory-bank-instructions.md" "./dist/.ai-files/dotopencode/rules/memory-bank/"
	@cp "prompts/memory-bank-instructions.md" "./dist/.ai-files/dotagents/rules/memory-bank/"
	@echo "✅ Memory bank successfully published to all agent directories:"
	@echo "   • ./dist/.ai-files/dotkilo/rules/memory-bank/"
	@echo "   • ./dist/.ai-files/dotopencode/rules/memory-bank/"
	@echo "   • ./dist/.ai-files/dotagents/rules/memory-bank/"


## Common tools installation routines

install-graphify:
	# Idempotent: fresh install, or upgrade when already present.
	# Needs graphifyy >= 0.9.75 — older releases ship a V1-only opencode
	# plugin (no default export) that opencode v2 rejects, and their global
	# install wrongly writes the plugin into the current directory instead of
	# ~/.config/opencode (fixed upstream; 0.9.124 verified 2026-11-30).
	pipx upgrade graphifyy || pipx install graphifyy
	pipx inject graphifyy openai
	# [mcp] extra (mcp + starlette) — required by the graphify-mcp entry point
	pipx inject graphifyy mcp starlette
	pipx inject graphifyy tree-sitter-hcl
	# remaining graphifyy[all] language parsers — without these .sql/.dm/.p/.ml/.lisp
	# files are silently dropped from the graph (see tree_sitter_sql warning #1745)
	pipx inject graphifyy tree-sitter-sql tree-sitter-dm tree-sitter-pascal tree-sitter-ocaml tree-sitter-commonlisp
	@$(MAKE) --no-print-directory check-mcp SERVER=graphify

## setup-tools — one-command provisioning for the two external servers the
## setup flow depends on:
##   graphify     reuse the installed CLI and report its path, else install it
##   repo-memory  the `memory` server from mcp-memory-service, same behavior
## Neither is registered in a repo's MCP config here — afterwards run:
##   ai-files mcp add repo-memory
setup-tools:
	@set -euo pipefail; \
	path="$$(command -v graphify 2>/dev/null || true)"; \
	if [ -n "$$path" ]; then \
		echo "✅ graphify: $$path"; \
	else \
		echo "graphify not found on PATH — installing (make install-graphify)"; \
		$(MAKE) --no-print-directory install-graphify; \
		path="$$(command -v graphify 2>/dev/null || true)"; \
		echo "✅ graphify: $${path:-installed — open a new shell to pick it up}"; \
	fi; \
	path="$$(command -v memory 2>/dev/null || true)"; \
	if [ -n "$$path" ]; then \
		echo "✅ repo-memory: $$path"; \
	else \
		echo "memory not found on PATH — installing (make install-mcp-memory-service)"; \
		$(MAKE) --no-print-directory install-mcp-memory-service; \
		path="$$(command -v memory 2>/dev/null || true)"; \
		echo "✅ repo-memory: $${path:-installed — open a new shell to pick it up}"; \
	fi; \
	echo "   Register per repo: ai-files mcp add repo-memory"

## graphify + local Ollama — register a custom LLM provider for the local
## Ollama (OpenAI-compatible) endpoint via `graphify provider add`.
## graphify ships a built-in `ollama` backend whose name cannot be overridden,
## so the custom entry is named `ollama-local`. Unlike the built-in, a custom
## provider requires its env-key at call time — export OLLAMA_API_KEY (any
## non-empty value; local Ollama ignores auth) before extract/label.
## Usage: graphify extract <path> --backend ollama-local
GRAPHIFY_OLLAMA_PROVIDER ?= ollama-local
GRAPHIFY_OLLAMA_HOST ?= http://localhost:11434
GRAPHIFY_OLLAMA_MODEL ?=
GRAPHIFY_OLLAMA_FORCE ?=

configure-graphify-ollama: _graphify-require
	@set -euo pipefail; \
	models_json="$$(curl -fsS --max-time 5 "$(GRAPHIFY_OLLAMA_HOST)/api/tags")" || { \
		echo "ERROR: Ollama not reachable at $(GRAPHIFY_OLLAMA_HOST) (override with GRAPHIFY_OLLAMA_HOST=…)"; \
		exit 1; \
	}; \
	model="$(GRAPHIFY_OLLAMA_MODEL)"; \
	if [ -z "$$model" ]; then \
		model="$$(printf '%s' "$$models_json" | jq -r '.models[0].model // empty' 2>/dev/null)"; \
	fi; \
	[ -n "$$model" ] || { \
		echo "ERROR: no models installed in local Ollama — run: ollama pull <model>  (or set GRAPHIFY_OLLAMA_MODEL=…)"; \
		exit 1; \
	}; \
	if [ "$(GRAPHIFY_OLLAMA_FORCE)" != "1" ] && graphify provider show "$(GRAPHIFY_OLLAMA_PROVIDER)" >/dev/null 2>&1; then \
		echo "✅ graphify provider '$(GRAPHIFY_OLLAMA_PROVIDER)' already configured (respecting existing setup):"; \
		graphify provider show "$(GRAPHIFY_OLLAMA_PROVIDER)"; \
		echo "   To re-register: make configure-graphify-ollama GRAPHIFY_OLLAMA_FORCE=1"; \
		exit 0; \
	fi; \
	graphify provider add "$(GRAPHIFY_OLLAMA_PROVIDER)" \
		--base-url "$(GRAPHIFY_OLLAMA_HOST)/v1" \
		--default-model "$$model" \
		--env-key OLLAMA_API_KEY < /dev/null; \
	echo "   • Use:        OLLAMA_API_KEY=x graphify extract <path> --backend $(GRAPHIFY_OLLAMA_PROVIDER)"; \
	echo "   • Default:    export OLLAMA_API_KEY=ollama in your shell profile — auto-detect"; \
	echo "                 then picks $(GRAPHIFY_OLLAMA_PROVIDER) whenever no paid API keys are set."

install-codegraph:
	@set -eu; \
	mkdir -p ./bin; \
	os="$$(uname -s)"; \
	arch="$$(uname -m)"; \
	case "$$os" in \
		Linux) os=linux ;; \
		Darwin) os=darwin ;; \
		*) echo "Unsupported OS: $$os" >&2; exit 1 ;; \
	esac; \
	case "$$arch" in \
		x86_64|amd64) arch=x64 ;; \
		arm64|aarch64) arch=arm64 ;; \
		*) echo "Unsupported architecture: $$arch" >&2; exit 1 ;; \
	esac; \
	target="$$os-$$arch"; \
	version="$$(curl -fsSLI -o /dev/null -w '%{url_effective}' \
		'https://github.com/colbymchenry/codegraph/releases/latest' \
		| sed -n 's#.*/releases/tag/##p')"; \
	[ -n "$$version" ] || { \
		echo "Could not determine latest CodeGraph version" >&2; \
		exit 1; \
	}; \
	url="https://github.com/colbymchenry/codegraph/releases/download/$$version/codegraph-$$target.tar.gz"; \
	echo "Installing CodeGraph $$version ($$target)..."; \
	tmp="$$(mktemp -d)"; \
	trap 'rm -rf "$$tmp"' EXIT; \
	curl -fsSL "$$url" -o "$$tmp/codegraph.tar.gz"; \
	rm -rf "./bin/.codegraph" ./bin/codegraph-*; \
	mkdir -p "./bin/.codegraph"; \
	tar -xzf "$$tmp/codegraph.tar.gz" \
		-C "./bin/.codegraph" \
		--strip-components=1; \
	ln -sfn ".codegraph/bin/codegraph" "./bin/codegraph"; \
	echo "Installed CodeGraph $$version ($$target)"; \
	echo "Executable: ./bin/codegraph"; \
	$(MAKE) --no-print-directory check-mcp SERVER=codegraph

## Node versions used by npm-CLI install targets + _install-node-wrapper.
## BMD_NODE — engine floor for bmad-method/openspec (their dep skills@1.x needs node >= 22.20.0).
## DEF_NODE — parsed from nvm's default alias file (same data `nvm alias default`
##   prints; nvm is a shell function, not an executable, so we read the file).
##   Handles "22.14" and "v22.14.0" forms; lts/* and "node" fall back to the pin.
##   Override: make DEF_NODE=vX.Y.Z (or NVM_DIR=...).
BMD_NODE ?= v22.20.0
NVM_DIR ?= $(HOME)/.nvm
DEF_NODE ?= $(shell v="$$(cat $(NVM_DIR)/alias/default 2>/dev/null || true)"; \
	if [ -n "$$v" ]; then ls "$(NVM_DIR)/versions/node/" 2>/dev/null | sort -V | grep "^v$${v#v}" | tail -n1 || echo v22.14.0; \
	else echo "v22.14.0"; fi)

# Instantiate bin/wrappers/_node-tool.template for TOOL=<cli> NODE=<vX.Y.Z> and
# symlink it into ~/.local/bin (install-cli-obsidian pattern). Idempotent.
_install-node-wrapper:
	@test -f bin/wrappers/_node-tool.template || { echo "template missing" >&2; exit 1; }
	@mkdir -p bin/wrappers "$(HOME)/.local/bin"
	@sed -e 's|@@TOOL@@|$(TOOL)|g' -e 's|@@NODE_BIN@@|$(HOME)/.nvm/versions/node/$(NODE)/bin|g' \
		bin/wrappers/_node-tool.template > bin/wrappers/$(TOOL)
	@chmod +x bin/wrappers/$(TOOL)
	@ln -sf "$(CURDIR)/bin/wrappers/$(TOOL)" "$(HOME)/.local/bin/$(TOOL)"
	@echo "✅ wrapper: $(HOME)/.local/bin/$(TOOL) → node $(NODE)"

install-spec-bmad:
	"$(HOME)/.nvm/versions/node/$(BMD_NODE)/bin/npm" install -g bmad-method
	@$(MAKE) --no-print-directory _install-node-wrapper TOOL=bmad-method NODE=$(BMD_NODE)
install-spec-bmad-local:
	npx bmad-method install
install-spec-kit:
	pipx upgrade specify-cli || pipx install git+https://github.com/github/spec-kit.git#egg=specify-cli
install-spec-openspec:
	"$(HOME)/.nvm/versions/node/$(BMD_NODE)/bin/npm" install -g @fission-ai/openspec@latest
	@$(MAKE) --no-print-directory _install-node-wrapper TOOL=openspec NODE=$(BMD_NODE)
install-spec-openspec-local:
	npx @fission-ai/openspec install
install-mermaid-cli:
	"$(HOME)/.nvm/versions/node/$(DEF_NODE)/bin/npm" install -g @mermaid-js/mermaid-cli
	@$(MAKE) --no-print-directory _install-node-wrapper TOOL=mmdc NODE=$(DEF_NODE)

# @BIN="$(HOME)/dotfiles/bin/claude"; \

install-cli-claude-code:
	@BIN="$(HOME)/.local/bin/claude"; \
	DL="$(HOME)/.claude/downloads"; \
	GCS="https://storage.googleapis.com/claude-code-dist-86c565f3-f756-42ad-8dfa-d59b1c096819/claude-code-releases"; \
	mkdir -p "$$(dirname $$BIN)" "$$DL"; \
	\
	case "$$(uname -s)" in \
		Darwin) OS=darwin ;; \
		Linux) OS=linux ;; \
	esac; \
	case "$$(uname -m)" in \
		x86_64|amd64) ARCH=x64 ;; \
		arm64|aarch64) ARCH=arm64 ;; \
	esac; \
	if [ "$$OS" = linux ] && ldd /bin/ls 2>&1 | grep -q musl; then \
		PLATFORM="linux-$${ARCH}-musl"; \
	else \
		PLATFORM="$${OS}-$${ARCH}"; \
	fi; \
	\
	VERSION="$$(curl -fsSL $$GCS/latest)"; \
	MANIFEST="$$(curl -fsSL $$GCS/$$VERSION/manifest.json)"; \
	CHECKSUM="$$(echo "$$MANIFEST" | jq -r '.platforms["'$$PLATFORM'"].checksum')"; \
	TMP="$$DL/claude-$$VERSION-$$PLATFORM"; \
	\
	curl -fsSL "$$GCS/$$VERSION/$$PLATFORM/claude" -o "$$TMP"; \
	if [ "$$OS" = darwin ]; then \
		echo "$$CHECKSUM  $$TMP" | shasum -a 256 -c -; \
	else \
		echo "$$CHECKSUM  $$TMP" | sha256sum -c -; \
	fi; \
	chmod +x "$$TMP"; \
	mv "$$TMP" "$$BIN"; \
	\
	"$$BIN" install $(TARGET); \
	echo "✅ Claude installed at $$BIN"

install-cli-aider:
	pipx upgrade aider-chat || pipx install aider-chat[all] --python $(shell which python)
	pipx inject aider-chat google-generativeai
	echo "Use cli command aider"
	echo "Refer: obsidian://open?vault=KB&file=pages%2FDEVELOPMENT%2FAI-WORKPLACE%2Fai-workpace-aider"
install-cli-taskmaster:
	"$(HOME)/.nvm/versions/node/$(DEF_NODE)/bin/npm" install -g task-master-ai
	@$(MAKE) --no-print-directory _install-node-wrapper TOOL=task-master NODE=$(DEF_NODE)
	echo "Use task-master init on a new project"

# LEGACY 1.x — APT package (superseded by portable 2.0 tar.gz). Kept for reference.
# install-antigravity-apt:
# 	sudo mkdir -p /etc/apt/keyrings
# 	curl -fsSL https://us-central1-apt.pkg.dev/doc/repo-signing-key.gpg | \
# 		sudo gpg --dearmor --yes -o /etc/apt/keyrings/antigravity-repo-key.gpg
# 	echo "deb [signed-by=/etc/apt/keyrings/antigravity-repo-key.gpg] https://us-central1-apt.pkg.dev/projects/antigravity-auto-updater-dev/ antigravity-debian main" | \
# 		sudo tee /etc/apt/sources.list.d/antigravity.list > /dev/null
# 	sudo apt update
# 	sudo apt install antigravity

# ── Antigravity 2.0 (portable tar.gz) ────────────────────────────────────────
# Upstream: https://storage.googleapis.com/antigravity-public/antigravity-hub/<ver>/linux-x64/Antigravity.tar.gz
# Latest <ver> is detected at install time from the official download page
# (ANTIGRAVITY2_DOWNLOAD_PAGE); pin with ANTIGRAVITY2_VERSION=<ver>, or bypass
# detection with ANTIGRAVITY2_URL=<full url>. A cached ~/Downloads/Antigravity.tar.gz
# is reused only when its size matches the resolved URL's Content-Length (stale → re-download).
# Bundle: Antigravity-x64/antigravity (ELF 197M), chrome-sandbox, locales/, resources/app.asar (icon at /icon.png 512×512)
# Installs to ~/apps/Antigravity2 (strip-components), exposes ~/.local/bin/antigravity2 + Desktop + applications launchers.
ANTIGRAVITY2_VERSION ?=
ANTIGRAVITY2_URL ?=
ANTIGRAVITY2_DOWNLOAD_PAGE ?= https://antigravity.google/download/
ANTIGRAVITY2_DEST ?= $(HOME)/apps/Antigravity2
ANTIGRAVITY2_TMP ?= /tmp/antigravity2.tar.gz

install-antigravity2:
	@set -euo pipefail; \
	DEST="$(ANTIGRAVITY2_DEST)"; TMP="$(ANTIGRAVITY2_TMP)"; ver=""; \
	if [ -n "$(ANTIGRAVITY2_URL)" ]; then \
		URL="$(ANTIGRAVITY2_URL)"; \
	else \
		if [ -n "$(ANTIGRAVITY2_VERSION)" ]; then \
			ver="$(ANTIGRAVITY2_VERSION)"; \
		else \
			match="$$(curl -fsSL "$(ANTIGRAVITY2_DOWNLOAD_PAGE)" | grep -oE 'antigravity-hub/[^/" ]+/linux-x64/Antigravity\.tar\.gz' | sed -n '1p' || true)"; \
			ver="$${match#antigravity-hub/}"; ver="$${ver%%/*}"; \
			[ -n "$$ver" ] || { echo "ERROR: could not detect latest Antigravity version from $(ANTIGRAVITY2_DOWNLOAD_PAGE) — pin with ANTIGRAVITY2_VERSION=<ver>" >&2; exit 1; }; \
			echo "   Detected latest Antigravity 2.0: $$ver"; \
		fi; \
		URL="https://storage.googleapis.com/antigravity-public/antigravity-hub/$$ver/linux-x64/Antigravity.tar.gz"; \
	fi; \
	LEGACY_DEST="$$HOME/Apps/Antigravity2"; DESKTOP_DIR="$$(xdg-user-dir DESKTOP 2>/dev/null || echo "$$HOME/Desktop")"; \
	if [ -d "$$LEGACY_DEST" ] && [ ! -d "$$DEST" ] && [ "$$LEGACY_DEST" != "$$DEST" ]; then echo "↪ Migrating legacy $$LEGACY_DEST → $$DEST"; mkdir -p "$$(dirname "$$DEST")"; mv "$$LEGACY_DEST" "$$DEST" 2>/dev/null || cp -a "$$LEGACY_DEST" "$$DEST"; fi; \
	echo "⬇️  Antigravity 2.0 $${ver:-$$(basename "$$URL")} → $$DEST"; \
	mkdir -p "$$DEST" "$$HOME/.local/bin" "$$HOME/.local/share/applications" "$$HOME/.local/share/icons" "$$DESKTOP_DIR"; \
	CACHE="$$HOME/Downloads/Antigravity.tar.gz"; use_cache=""; \
	if [ -f "$$CACHE" ]; then \
		remote_size="$$(curl -fsSI "$$URL" | tr -d '\r' | sed -n 's/^[Cc]ontent-[Ll]ength:[[:space:]]*\([0-9][0-9]*\).*/\1/p' | tail -n1 || true)"; \
		cache_size="$$(stat -c %s "$$CACHE" 2>/dev/null || echo 0)"; \
		if [ -n "$$remote_size" ] && [ "$$remote_size" = "$$cache_size" ]; then use_cache=1; fi; \
	fi; \
	if [ -n "$$use_cache" ]; then \
		echo "   Using cached $$CACHE (size matches latest — still current; rm to force re-download)"; \
		cp "$$CACHE" "$$TMP"; \
	else \
		echo "   Downloading $$URL"; \
		curl -fsSL "$$URL" -o "$$TMP"; \
	fi; \
	echo "   Extracting → $$DEST (strip top-level Antigravity-x64/)"; \
	tar -xzf "$$TMP" -C "$$DEST" --strip-components=1; \
	chmod +x "$$DEST/antigravity"; \
	if [ -f "$$DEST/chrome-sandbox" ]; then \
		if sudo -n true 2>/dev/null; then \
			sudo chown root:root "$$DEST/chrome-sandbox" 2>/dev/null || true; \
			sudo chmod 4755 "$$DEST/chrome-sandbox" 2>/dev/null || chmod 4755 "$$DEST/chrome-sandbox" || chmod 0755 "$$DEST/chrome-sandbox"; \
		else \
			chmod 4755 "$$DEST/chrome-sandbox" 2>/dev/null || chmod 0755 "$$DEST/chrome-sandbox"; \
		fi; \
	fi; \
	echo "   Extracting icon from resources/app.asar"; \
	ICON_DST="$$DEST/icon.png"; ICON_SHARE="$$HOME/.local/share/icons/antigravity2.png"; ICON_SRC=""; \
	if [ -f "$$DEST/resources/app.asar" ]; then \
		ASAR_TMP="$$(mktemp -d)"; \
		if command -v npx >/dev/null 2>&1 && npx --yes @electron/asar extract "$$DEST/resources/app.asar" "$$ASAR_TMP" >/dev/null 2>&1 && [ -f "$$ASAR_TMP/icon.png" ]; then \
			cp "$$ASAR_TMP/icon.png" "$$ICON_DST"; ICON_SRC="$$ICON_DST"; \
		else \
			echo "   ⚠️  asar extract failed — trying pixmap fallback"; \
			if [ -f "/usr/share/pixmaps/antigravity.png" ]; then cp "/usr/share/pixmaps/antigravity.png" "$$ICON_DST" && ICON_SRC="$$ICON_DST"; fi; \
		fi; \
		rm -rf "$$ASAR_TMP"; \
		if [ -n "$$ICON_SRC" ] && [ -f "$$ICON_SRC" ]; then cp -f "$$ICON_SRC" "$$ICON_SHARE" 2>/dev/null || true; fi; \
	fi; \
	if [ ! -f "$$ICON_DST" ] && [ -f "/usr/share/pixmaps/antigravity.png" ]; then cp "/usr/share/pixmaps/antigravity.png" "$$ICON_DST"; cp -f "/usr/share/pixmaps/antigravity.png" "$$ICON_SHARE" 2>/dev/null || true; ICON_SRC="$$ICON_DST"; fi; \
	ICON_FIELD="$$ICON_SHARE"; if [ ! -f "$$ICON_FIELD" ] && [ -f "$$ICON_DST" ]; then ICON_FIELD="$$ICON_DST"; elif [ ! -f "$$ICON_FIELD" ]; then ICON_FIELD="antigravity"; fi; \
	echo "   Creating launchers (Icon=$$ICON_FIELD)"; \
	ln -sf "$$DEST/antigravity" "$$HOME/.local/bin/antigravity2"; \
	_write_desktop() { dest="$$1"; icon="$$2"; bin="$$3"; \
		printf '%s\n' '[Desktop Entry]' 'Name=Antigravity 2' 'Comment=Antigravity 2.0 — Agentic Desktop (portable tar.gz)' 'GenericName=Text Editor' "Exec=$$bin %F" "Icon=$$icon" 'Type=Application' 'StartupNotify=false' 'StartupWMClass=Antigravity' 'Categories=TextEditor;Development;IDE;' 'MimeType=application/x-antigravity-workspace;' 'Keywords=vscode;' 'Actions=new-window;' '' '[Desktop Action new-window]' 'Name=New Window' "Exec=$$bin --new-window %F" "Icon=$$icon" > "$$dest"; \
	}; \
	_write_desktop "$$HOME/.local/share/applications/antigravity2.desktop" "$$ICON_FIELD" "$$DEST/antigravity"; chmod 644 "$$HOME/.local/share/applications/antigravity2.desktop"; \
	_write_desktop "$$DESKTOP_DIR/antigravity2.desktop" "$$ICON_FIELD" "$$DEST/antigravity"; chmod 644 "$$DESKTOP_DIR/antigravity2.desktop"; chmod +x "$$DESKTOP_DIR/antigravity2.desktop" 2>/dev/null || true; gio set "$$DESKTOP_DIR/antigravity2.desktop" metadata::trusted true 2>/dev/null || true; \
	if command -v update-desktop-database >/dev/null 2>&1; then update-desktop-database "$$HOME/.local/share/applications" 2>/dev/null || true; fi; \
	if command -v gtk-update-icon-cache >/dev/null 2>&1; then gtk-update-icon-cache -f -t "$$HOME/.local/share/icons" 2>/dev/null || true; fi; \
	echo "✅ Antigravity 2.0 installed to $$DEST"; \
	echo "   • Binary : $$DEST/antigravity"; \
	echo "   • CLI    : $$HOME/.local/bin/antigravity2 → $$DEST/antigravity"; \
	echo "   • App    : $$HOME/.local/share/applications/antigravity2.desktop"; \
	echo "   • Desktop: $$DESKTOP_DIR/antigravity2.desktop"; \
	echo "   • Icon   : $$ICON_FIELD"; \
	if [ -f "$$LEGACY_DEST/antigravity" ] && [ "$$LEGACY_DEST" != "$$DEST" ]; then echo "   (legacy $$LEGACY_DEST still exists — remove with: rm -rf ~/Apps/Antigravity2)"; fi; \
	if ! echo "$$PATH" | tr ':' '\n' | grep -qx "$$HOME/.local/bin"; then echo "   ⚠️  Add to PATH: export PATH=\"$$HOME/.local/bin:\$$PATH\""; fi

install-antigravity-pack: install-antigravity2 install-antigravity-ide install-cli-antigravity
	@echo ""
	@echo "✅ antigravity pack complete — binaries:"
	@printf "   • Antigravity2  %s  (CLI: %s)\n"  "$(ANTIGRAVITY2_DEST)/antigravity"  "$(HOME)/.local/bin/antigravity2"
	@printf "   • IDE           %s  (CLI: %s, %s)\n" "$(ANTIGRAVITY_IDE_DEST)/antigravity-ide" "$(HOME)/.local/bin/antigravity-ide" "$(HOME)/.local/bin/agy-ide"
	@printf "   • CLI  agy      %s  (alias %s)\n" "$(CURDIR)/bin/agy" "$(CURDIR)/bin/antigravity"

install-antigravity: install-antigravity2

uninstall-antigravity-pack: uninstall-antigravity2 uninstall-antigravity-ide
	@rm -f "$(CURDIR)/bin/agy" "$(CURDIR)/bin/antigravity"
	@echo "✅ antigravity pack uninstalled"

uninstall-antigravity2:
	@set -euo pipefail; \
	DEST="$(ANTIGRAVITY2_DEST)"; LEGACY_DEST="$$HOME/Apps/Antigravity2"; DESKTOP_DIR="$$(xdg-user-dir DESKTOP 2>/dev/null || echo "$$HOME/Desktop")"; \
	echo "Removing Antigravity 2.0 ($$DEST)"; \
	rm -rf "$$DEST" "$$LEGACY_DEST"; \
	rm -f "$$HOME/.local/bin/antigravity2" "$$HOME/.local/share/applications/antigravity2.desktop" "$$DESKTOP_DIR/antigravity2.desktop" "$$HOME/.local/share/icons/antigravity2.png"; \
	if command -v update-desktop-database >/dev/null 2>&1; then update-desktop-database "$$HOME/.local/share/applications" 2>/dev/null || true; fi; \
	echo "✅ Uninstalled"

# ── Antigravity IDE (portable tar.gz) ────────────────────────────────────────
# Upstream: https://edgedl.me.gvt1.com/edgedl/release2/j0qc3/antigravity/stable/<ver>/linux-x64/Antigravity%20IDE.tar.gz
# Latest <ver> is detected at install time from the official download page
# (ANTIGRAVITY_IDE_DOWNLOAD_PAGE); pin with ANTIGRAVITY_IDE_VERSION=<ver>, or
# bypass detection with ANTIGRAVITY_IDE_URL=<full url>. A cached ~/Downloads/
# Antigravity IDE.tar.gz is reused only when its size matches the resolved
# URL's Content-Length (stale → re-download).
# Bundle: "Antigravity IDE"/antigravity-ide (ELF 191M), bin/antigravity-ide (wrapper), chrome-sandbox, locales/, resources/app/ (VS Code fork)
#         icon at resources/app/resources/linux/code.png (1024×1024). 18629 files, ~230 MB.
# Installs to ~/apps/AntigravityIDE (strip-components), exposes ~/.local/bin/antigravity-ide (+ agy-ide alias) + Desktop + applications launchers.
ANTIGRAVITY_IDE_VERSION ?=
ANTIGRAVITY_IDE_URL ?=
ANTIGRAVITY_IDE_DOWNLOAD_PAGE ?= https://antigravity.google/download/
ANTIGRAVITY_IDE_DEST ?= $(HOME)/apps/AntigravityIDE
ANTIGRAVITY_IDE_TMP ?= /tmp/antigravity-ide.tar.gz

install-antigravity-ide:
	@set -euo pipefail; \
	DEST="$(ANTIGRAVITY_IDE_DEST)"; TMP="$(ANTIGRAVITY_IDE_TMP)"; ver=""; \
	if [ -n "$(ANTIGRAVITY_IDE_URL)" ]; then \
		URL="$(ANTIGRAVITY_IDE_URL)"; \
	else \
		if [ -n "$(ANTIGRAVITY_IDE_VERSION)" ]; then \
			ver="$(ANTIGRAVITY_IDE_VERSION)"; \
		else \
			match="$$(curl -fsSL "$(ANTIGRAVITY_IDE_DOWNLOAD_PAGE)" | grep -oE 'antigravity/stable/[^/" ]+/linux-x64/Antigravity%20IDE\.tar\.gz' | sed -n '1p' || true)"; \
			ver="$${match#antigravity/stable/}"; ver="$${ver%%/*}"; \
			[ -n "$$ver" ] || { echo "ERROR: could not detect latest Antigravity IDE version from $(ANTIGRAVITY_IDE_DOWNLOAD_PAGE) — pin with ANTIGRAVITY_IDE_VERSION=<ver>" >&2; exit 1; }; \
			echo "   Detected latest Antigravity IDE: $$ver"; \
		fi; \
		URL="https://edgedl.me.gvt1.com/edgedl/release2/j0qc3/antigravity/stable/$$ver/linux-x64/Antigravity%20IDE.tar.gz"; \
	fi; \
	DESKTOP_DIR="$$(xdg-user-dir DESKTOP 2>/dev/null || echo "$$HOME/Desktop")"; \
	DISP_URL="$$(printf '%s' "$$URL" | sed 's/%20/ /g')"; \
	echo "⬇️  Antigravity IDE $${ver:-$$(basename "$$DISP_URL")} → $$DEST"; \
	mkdir -p "$$DEST" "$$HOME/.local/bin" "$$HOME/.local/share/applications" "$$HOME/.local/share/icons" "$$DESKTOP_DIR"; \
	CACHE="$$HOME/Downloads/Antigravity IDE.tar.gz"; use_cache=""; \
	if [ -f "$$CACHE" ]; then \
		remote_size="$$(curl -fsSI "$$URL" | tr -d '\r' | sed -n 's/^[Cc]ontent-[Ll]ength:[[:space:]]*\([0-9][0-9]*\).*/\1/p' | tail -n1 || true)"; \
		cache_size="$$(stat -c %s "$$CACHE" 2>/dev/null || echo 0)"; \
		if [ -n "$$remote_size" ] && [ "$$remote_size" = "$$cache_size" ]; then use_cache=1; fi; \
	fi; \
	if [ -n "$$use_cache" ]; then \
		echo "   Using cached $$CACHE (size matches latest — still current; rm to force re-download)"; \
		cp "$$CACHE" "$$TMP"; \
	else \
		echo "   Downloading $$URL"; \
		curl -fsSL "$$URL" -o "$$TMP"; \
	fi; \
	echo "   Extracting → $$DEST (strip top-level 'Antigravity IDE/')"; \
	tar -xzf "$$TMP" -C "$$DEST" --strip-components=1; \
	chmod +x "$$DEST/antigravity-ide" 2>/dev/null || true; chmod +x "$$DEST/bin/antigravity-ide" 2>/dev/null || true; \
	if [ -f "$$DEST/chrome-sandbox" ]; then \
		if sudo -n true 2>/dev/null; then \
			sudo chown root:root "$$DEST/chrome-sandbox" 2>/dev/null || true; \
			sudo chmod 4755 "$$DEST/chrome-sandbox" 2>/dev/null || chmod 4755 "$$DEST/chrome-sandbox" || chmod 0755 "$$DEST/chrome-sandbox"; \
		else \
			chmod 4755 "$$DEST/chrome-sandbox" 2>/dev/null || chmod 0755 "$$DEST/chrome-sandbox"; \
		fi; \
	fi; \
	echo "   Installing icon"; \
	ICON_SRC_CAND="$$DEST/resources/app/resources/linux/code.png"; ICON_DST="$$DEST/icon.png"; ICON_SHARE="$$HOME/.local/share/icons/antigravity-ide.png"; ICON_FIELD=""; \
	if [ -f "$$ICON_SRC_CAND" ]; then cp -f "$$ICON_SRC_CAND" "$$ICON_DST"; cp -f "$$ICON_SRC_CAND" "$$ICON_SHARE" 2>/dev/null || true; ICON_FIELD="$$ICON_SHARE"; \
	elif [ -f "$$DEST/icon.png" ]; then cp -f "$$DEST/icon.png" "$$ICON_SHARE" 2>/dev/null || true; ICON_FIELD="$$ICON_SHARE"; \
	elif [ -f "/usr/share/pixmaps/antigravity.png" ]; then cp -f "/usr/share/pixmaps/antigravity.png" "$$ICON_DST"; cp -f "/usr/share/pixmaps/antigravity.png" "$$ICON_SHARE" 2>/dev/null || true; ICON_FIELD="$$ICON_SHARE"; \
	else ICON_FIELD="antigravity-ide"; fi; \
	if [ ! -f "$$ICON_FIELD" ] && [ -f "$$ICON_DST" ]; then ICON_FIELD="$$ICON_DST"; fi; \
	echo "   Creating launchers (Icon=$$ICON_FIELD)"; \
	ln -sf "$$DEST/antigravity-ide" "$$HOME/.local/bin/antigravity-ide"; \
	ln -sf "antigravity-ide" "$$HOME/.local/bin/agy-ide"; \
	chmod +x "$$HOME/.local/bin/antigravity-ide" 2>/dev/null || true; \
	_write_desktop() { dest="$$1"; icon="$$2"; bin="$$3"; \
		printf '%s\n' '[Desktop Entry]' 'Name=Antigravity IDE' 'Comment=Antigravity IDE — VS Code fork (portable tar.gz)' 'GenericName=Text Editor' "Exec=$$bin %F" "Icon=$$icon" 'Type=Application' 'StartupNotify=false' 'StartupWMClass=Antigravity IDE' 'Categories=TextEditor;Development;IDE;' 'MimeType=application/x-antigravity-workspace;' 'Keywords=vscode;antigravity;' 'Actions=new-window;' '' '[Desktop Action new-window]' 'Name=New Window' "Exec=$$bin --new-window %F" "Icon=$$icon" > "$$dest"; \
	}; \
	_write_desktop "$$HOME/.local/share/applications/antigravity-ide.desktop" "$$ICON_FIELD" "$$DEST/antigravity-ide"; chmod 644 "$$HOME/.local/share/applications/antigravity-ide.desktop"; \
	_write_desktop "$$DESKTOP_DIR/antigravity-ide.desktop" "$$ICON_FIELD" "$$DEST/antigravity-ide"; chmod 644 "$$DESKTOP_DIR/antigravity-ide.desktop"; chmod +x "$$DESKTOP_DIR/antigravity-ide.desktop" 2>/dev/null || true; gio set "$$DESKTOP_DIR/antigravity-ide.desktop" metadata::trusted true 2>/dev/null || true; \
	if command -v update-desktop-database >/dev/null 2>&1; then update-desktop-database "$$HOME/.local/share/applications" 2>/dev/null || true; fi; \
	if command -v gtk-update-icon-cache >/dev/null 2>&1; then gtk-update-icon-cache -f -t "$$HOME/.local/share/icons" 2>/dev/null || true; fi; \
	echo "✅ Antigravity IDE installed to $$DEST"; \
	echo "   • Binary : $$DEST/antigravity-ide  (+ $$DEST/bin/antigravity-ide wrapper)"; \
	echo "   • CLI    : $$HOME/.local/bin/antigravity-ide → $$DEST/antigravity-ide  (alias agy-ide)"; \
	echo "   • App    : $$HOME/.local/share/applications/antigravity-ide.desktop"; \
	echo "   • Desktop: $$DESKTOP_DIR/antigravity-ide.desktop"; \
	echo "   • Icon   : $$ICON_FIELD  (source: $$ICON_SRC_CAND)"; \
	if ! echo "$$PATH" | tr ':' '\n' | grep -qx "$$HOME/.local/bin"; then echo "   ⚠️  Add to PATH: export PATH=\"$$HOME/.local/bin:\$$PATH\""; fi

uninstall-antigravity-ide:
	@set -euo pipefail; \
	DEST="$(ANTIGRAVITY_IDE_DEST)"; DESKTOP_DIR="$$(xdg-user-dir DESKTOP 2>/dev/null || echo "$$HOME/Desktop")"; \
	echo "Removing Antigravity IDE ($$DEST)"; \
	rm -rf "$$DEST"; \
	rm -f "$$HOME/.local/bin/antigravity-ide" "$$HOME/.local/bin/agy-ide" "$$HOME/.local/share/applications/antigravity-ide.desktop" "$$DESKTOP_DIR/antigravity-ide.desktop" "$$HOME/.local/share/icons/antigravity-ide.png"; \
	if command -v update-desktop-database >/dev/null 2>&1; then update-desktop-database "$$HOME/.local/share/applications" 2>/dev/null || true; fi; \
	echo "✅ Uninstalled"

install-ai-goose-cli:
	@set -e; \
        LATEST_TAG="$$(curl -fsSLI -o /dev/null -w '%{url_effective}' \
                "https://github.com/block/goose/releases/latest" | sed -n 's#.*/releases/tag/##p')"; \
        echo "Latest goose release: $$LATEST_TAG"; \
        echo "Downloading installer..."; \
        curl -fsSL \
                "https://github.com/block/goose/releases/download/$$LATEST_TAG/download_cli.sh" \
                -o /tmp/download_goose_cli.sh; \
        chmod +x /tmp/download_goose_cli.sh; \
        echo "Installing goose to $$HOME/dotfiles/bin"; \
        GOOSE_BIN_DIR="$$HOME/ai-files/bin" \
                bash /tmp/download_goose_cli.sh

install-aider-desk:
	@set -e; \
	echo "Detecting latest aider-desk release..."; \
	TAG="$$(curl -fsSLI -o /dev/null -w '%{url_effective}' \
		"https://github.com/hotovo/aider-desk/releases/latest" | sed -n 's#.*/releases/tag/##p')"; \
	APPIMAGE_URL="https://github.com$$(curl -fsSL "https://github.com/hotovo/aider-desk/releases/expanded_assets/$$TAG" \
		| grep -oE 'href="[^"]*x86_64\.AppImage"' | head -n1 | sed 's/^href="//; s/"$$//')"; \
	if [ -z "$$APPIMAGE_URL" ]; then \
		echo "ERROR: x86_64 AppImage not found for $$TAG"; \
		exit 1; \
	fi; \
	BIN_DIR="$(CURDIR)/bin"; mkdir -p "$$BIN_DIR"; \
	echo "Latest version: $$TAG"; \
	rm -f "$$BIN_DIR"/aider-desk-*-x86_64.AppImage; \
	DEST="$$BIN_DIR/$$(basename $$APPIMAGE_URL)"; \
	echo "Downloading to $$DEST"; \
	curl -fsSL "$$APPIMAGE_URL" -o "$$DEST"; \
	chmod +x "$$DEST"; \
	ln -sfn "$$(basename "$$DEST")" "$$BIN_DIR/aider-desk.AppImage"; \
	if ls "$$HOME/Applications"/aider-desk*.AppImage >/dev/null 2>&1; then \
		echo "   Note: old copy still in ~/Applications — remove manually if unused"; \
	fi; \
	echo "aider-desk installed successfully to $$DEST"

install-desktop-ai-goose:
	@set -e; \
        echo "Detecting latest goose desktop release..."; \
        TAG="$$(curl -fsSLI -o /dev/null -w '%{url_effective}' \
                "https://github.com/block/goose/releases/latest" | sed -n 's#.*/releases/tag/##p')"; \
        DEB_URL="https://github.com$$(curl -fsSL "https://github.com/block/goose/releases/expanded_assets/$$TAG" \
                | grep -oE 'href="[^"]*goose_[^"]*_amd64\.deb"' | head -n1 | sed 's/^href="//; s/"$$//')"; \
        if [ -z "$$DEB_URL" ]; then \
                echo "ERROR: amd64 .deb not found for $$TAG"; \
                exit 1; \
        fi; \
        DEB_FILE="/tmp/$$(basename $$DEB_URL)"; \
        echo "Latest version: $$TAG"; \
        echo "Downloading $$DEB_FILE"; \
        curl -fsSL "$$DEB_URL" -o "$$DEB_FILE"; \
        echo "Installing goose desktop (requires sudo)..."; \
        sudo dpkg -i "$$DEB_FILE"; \
        echo "goose desktop installed successfully"

install-opencode-desktop:
	@set -e; \
	case "$$(uname -m)" in x86_64|amd64) A=linux-x86_64;; aarch64|arm64) A=linux-arm64;; *) echo "Unsupported arch: $$(uname -m)" >&2; exit 1;; esac; \
	APPIMAGE_URL="https://opencode.ai/update/api/latest/desktop/opencode/opencode-desktop-$$A.AppImage"; \
	BIN_DIR="$(CURDIR)/bin"; mkdir -p "$$BIN_DIR"; \
	DEST="$$BIN_DIR/opencode-desktop.AppImage"; \
	echo "Downloading to $$DEST"; \
	curl -fsSL "$$APPIMAGE_URL" -o "$$DEST"; \
	chmod +x "$$DEST";\
	if [ -f "$$HOME/Applications/opencode-desktop.AppImage" ]; then \
		echo "   Note: old copy still in ~/Applications — remove manually if unused"; \
	fi; \
	echo "opencode-desktop installed successfully to $$DEST"

# ── OpenCode v1 (legacy — GitHub-release distribution) → bin/opencode1 ───────
# v1 is discontinued upstream, superseded by the npm-distributed v2 (→ bin/opencode).
install-cli-opencode1:
	@set -euo pipefail; \
	mkdir -p "$(CURDIR)/bin"; \
	os="$$(uname -s | tr '[:upper:]' '[:lower:]')"; \
	case "$$os" in \
		darwin*) archive="opencode-darwin-x64.zip" ;; \
		linux*)  archive="opencode-linux-x64.tar.gz" ;; \
		*) echo "unsupported os: $$os"; exit 1 ;; \
	esac; \
	url="https://github.com/anomalyco/opencode/releases/latest/download/$$archive"; \
	tmp="$$(mktemp -d)"; \
	echo "Downloading $$url"; \
	curl -fsSL "$$url" -o "$$tmp/$$archive"; \
	case "$$archive" in \
		*.tar.gz) tar -xzf "$$tmp/$$archive" -C "$$tmp" ;; \
		*.zip) unzip -q "$$tmp/$$archive" -d "$$tmp" ;; \
	esac; \
	mv "$$tmp/opencode" "$(CURDIR)/bin/opencode1"; \
	chmod +x "$(CURDIR)/bin/opencode1"; \
	rm -rf "$$tmp"; \
	echo "Installed to $(CURDIR)/bin/opencode1"

# ── OpenCode v2 (npm-registry distribution) → bin/opencode ───────────────────
# v2 is NOT a Node.js app at runtime: the npm package ships a self-contained
# native binary at package/bin/opencode (TypeScript compiled via Bun). npm is
# only the CDN — no Node.js/Bun needed on the host. VERIFIED 2026-11-30: package
# @opencode/cli-linux-x64@2.4.3 contains package.json + bin/opencode (ELF, 275MB).
# Downloads the EXACT artifact — no remote install script is ever executed:
#   1. latest version from https://opencode.ai/update/api/latest/cli/npm
#      {"version":"2.4.3","metadata":{"package":"@opencode/cli"}}
#      (or OPENCODE2_VERSION=<ver> to pin; leading 'v' stripped)
#   2. tarball URL + sha512 from the registry's version metadata
#      (dist.tarball / dist.integrity); download verified against that sha512
#   3. tar + install the binary; only the binary itself is ever executed
# target = <os>-<arch>[-baseline][-musl]  (baseline = x64 CPU without AVX2)
# Installed as bin/opencode (primary CLI). Legacy v1 (GitHub-release build)
# lives at bin/opencode1 via install-cli-opencode1. Pre-migration releases 404
# under @opencode and are retried under the legacy @opencode-ai scope.
# ponytail: darwin rosetta/AVX2 probing skipped — hosts here are linux; an Intel
# Mac or pre-2013 x64 CPU would need the target adjusted by hand.
OPENCODE2_VERSION ?=
install-cli-opencode:
	@set -euo pipefail; \
	BIN_DIR="$(CURDIR)/bin"; mkdir -p "$$BIN_DIR"; \
	case "$$(uname -s)" in Darwin) os=darwin;; Linux) os=linux;; *) echo "Unsupported OS: $$(uname -s)" >&2; exit 1;; esac; \
	case "$$(uname -m)" in x86_64|amd64) arch=x64;; arm64|aarch64) arch=arm64;; *) echo "Unsupported arch: $$(uname -m)" >&2; exit 1;; esac; \
	target="$$os-$$arch"; \
	if [ "$$arch" = x64 ] && [ "$$os" = linux ] && ! grep -qwi avx2 /proc/cpuinfo 2>/dev/null; then target="$$target-baseline"; fi; \
	if [ "$$os" = linux ] && { [ -f /etc/alpine-release ] || ldd --version 2>&1 | grep -qi musl; }; then target="$$target-musl"; fi; \
	if [ -n "$(OPENCODE2_VERSION)" ]; then \
		ver="$(OPENCODE2_VERSION)"; ver="$${ver#v}"; scope="@opencode"; \
	else \
		meta="$$(curl -fsSL https://opencode.ai/update/api/latest/cli/npm)"; \
		ver="$$(printf '%s' "$$meta" | sed -n 's/.*"version":"\([^"]*\)".*/\1/p')"; \
		pkg="$$(printf '%s' "$$meta" | sed -n 's/.*"package":"\([^"]*\)".*/\1/p')"; \
		scope="$${pkg%/cli}"; \
		[ -n "$$ver" ] && [ -n "$$scope" ] || { echo "ERROR: could not resolve latest OpenCode version" >&2; exit 1; }; \
	fi; \
	tmp="$$(mktemp -d)"; trap 'rm -rf "$$tmp"' EXIT INT TERM; \
	status="$$(curl -s -o "$$tmp/meta.json" -w '%{http_code}' "https://registry.npmjs.org/$$scope%2fcli-$$target/$$ver" || true)"; \
	if [ "$$status" = "404" ] && [ -n "$(OPENCODE2_VERSION)" ]; then \
		scope="@opencode-ai"; \
		status="$$(curl -s -o "$$tmp/meta.json" -w '%{http_code}' "https://registry.npmjs.org/$$scope%2fcli-$$target/$$ver" || true)"; \
	fi; \
	[ "$$status" = "200" ] || { echo "ERROR: OpenCode $$ver not published for $$target (registry HTTP '$$status')" >&2; exit 1; }; \
	url="$$(sed -n 's/.*"tarball":"\([^"]*\)".*/\1/p' "$$tmp/meta.json")"; \
	integrity="$$(sed -n 's/.*"integrity":"\([^"]*\)".*/\1/p' "$$tmp/meta.json")"; \
	[ -n "$$url" ] && [ -n "$$integrity" ] || { echo "ERROR: registry metadata missing tarball/integrity for $$ver" >&2; exit 1; }; \
	echo "Downloading OpenCode v2 $$ver ($$target) — $$url"; \
	curl -fsSL "$$url" -o "$$tmp/opencode.tgz"; \
	sha512="$$(printf '%s' "$${integrity#sha512-}" | base64 -d | od -An -tx1 -v | tr -d ' \n')"; \
	echo "$$sha512  $$tmp/opencode.tgz" | sha512sum -c - >/dev/null \
		|| { echo "ERROR: sha512 mismatch — $$url" >&2; exit 1; }; \
	echo "  ✅ sha512 verified against registry integrity: $$integrity"; \
	tar -xzf "$$tmp/opencode.tgz" -C "$$tmp"; \
	[ -f "$$tmp/package/bin/opencode" ] || { echo "ERROR: tarball has no package/bin/opencode" >&2; exit 1; }; \
	install -m 0755 "$$tmp/package/bin/opencode" "$$BIN_DIR/opencode"; \
	echo "✅ OpenCode v2 $$ver ($$target) → $$BIN_DIR/opencode"; \
	"$$BIN_DIR/opencode" --version 2>&1 | head -n 5 || true; \
	if ! echo "$$PATH" | tr ':' '\n' | grep -qx "$$BIN_DIR"; then echo "Add to PATH: export PATH=\"$$BIN_DIR:\$$PATH\""; fi

# ── Antigravity CLI (agy) — single binary → ~/ai-files/bin/ ─────────────────
# Upstream installer: https://antigravity.google/cli/install.sh  (shells out to agy install)
# Manifest: https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/<platform>.json
# Payload: cli_linux_x64.tar.gz (one file: "antigravity" 199M ELF) → installed as "agy", sha512-verified
# Supports ANTIGRAVITY_CLI_VERSION=<ver> pin or latest (default resolves via manifest)
ANTIGRAVITY_CLI_VERSION ?=
ANTIGRAVITY_CLI_MANIFEST_BASE ?= https://antigravity-cli-auto-updater-974169037036.us-central1.run.app
install-cli-antigravity:
	@set -euo pipefail; \
	BIN_DIR="$(CURDIR)/bin"; mkdir -p "$$BIN_DIR"; \
	case "$$(uname -s)" in Darwin) os=darwin;; Linux) os=linux;; *) echo "Unsupported OS: $$(uname -s)" >&2; exit 1;; esac; \
	case "$$(uname -m)" in x86_64|amd64) arch=amd64;; arm64|aarch64) arch=arm64;; *) echo "Unsupported arch: $$(uname -m)" >&2; exit 1;; esac; \
	if [ "$$os" = linux ] && { [ -f /lib/libc.musl-x86_64.so.1 ] || [ -f /lib/libc.musl-aarch64.so.1 ] || ldd /bin/ls 2>&1 | grep -q musl; }; then plat="linux_$${arch}_musl"; \
	elif [ "$$os" = linux ]; then plat="linux_$${arch}"; else plat="$${os}_$${arch}"; fi; \
	if [ -n "$(ANTIGRAVITY_CLI_VERSION)" ]; then \
		ver="$(ANTIGRAVITY_CLI_VERSION)"; ver="$${ver#v}"; \
		case "$$ver" in *[!0-9A-Za-z.-]*) echo "invalid ANTIGRAVITY_CLI_VERSION: $$ver" >&2; exit 1;; esac; \
		case "$$plat" in linux_amd64) url="https://storage.googleapis.com/antigravity-public/antigravity-cli/$$ver-5830032204103680/linux-x64/cli_linux_x64.tar.gz";; \
			linux_arm64) url="https://storage.googleapis.com/antigravity-public/antigravity-cli/$$ver-5830032204103680/linux-arm64/cli_linux_arm64.tar.gz";; \
			darwin_amd64) url="https://storage.googleapis.com/antigravity-public/antigravity-cli/$$ver-5830032204103680/darwin-x64/cli_mac_x64.tar.gz";; \
			darwin_arm64) url="https://storage.googleapis.com/antigravity-public/antigravity-cli/$$ver-5830032204103680/darwin-arm/cli_mac_arm64.tar.gz";; \
			*) echo "pinned version: unsupported platform $$plat" >&2; exit 1;; esac; \
		echo "Antigravity CLI $$ver (pinned, platform $$plat)"; \
		sha512=""; \
	else \
		manifest_url="$(ANTIGRAVITY_CLI_MANIFEST_BASE)/manifests/$$plat.json"; \
		echo "Resolving Antigravity CLI (platform $$plat) via $$manifest_url"; \
		manifest="$$(curl -fsSL "$$manifest_url")"; test -n "$$manifest" || { echo "could not fetch manifest" >&2; exit 1; }; \
		ver="$$(printf '%s' "$$manifest" | sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"; \
		url="$$(printf '%s' "$$manifest" | sed -n 's/.*"url"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"; \
		sha512="$$(printf '%s' "$$manifest" | sed -n 's/.*"sha512"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"; \
		test -n "$$url" || { echo "manifest missing url" >&2; exit 1; }; \
		echo "Latest: $$ver  sha512 $${sha512:0:16}…"; \
	fi; \
	tmp="$$(mktemp -d)"; trap 'rm -rf "$$tmp"' EXIT INT TERM; \
	archive="$$tmp/cli.tar.gz"; echo "Downloading $$url"; curl -fsSL "$$url" -o "$$archive"; \
	if [ -n "$$sha512" ]; then \
		echo "$$sha512  $$archive" | sha512sum -c -; \
	else echo "⚠️  No sha512 for pinned build — skipping verification"; fi; \
	tar -xzf "$$archive" -C "$$tmp" antigravity; test -f "$$tmp/antigravity" || { echo "tar missing antigravity" >&2; exit 1; }; \
	install -m 0755 "$$tmp/antigravity" "$$BIN_DIR/agy"; \
	ln -sf agy "$$BIN_DIR/antigravity"; \
	echo "✅ agy $$ver ($$plat) → $$BIN_DIR/agy  (alias antigravity)"; \
	"$$BIN_DIR/agy" --version 2>&1 | head -n 5 || true; \
	if ! echo "$$PATH" | tr ':' '\n' | grep -qx "$$BIN_DIR"; then echo "Add to PATH: export PATH=\"$$BIN_DIR:\$$PATH\""; fi

# ── agent-browser (vercel-labs) — browser automation CLI for AI agents ──────
# Raw binary asset from GitHub releases (no archive, no published checksums —
# TLS only, like install-grok-amd64). Resolves latest tag unless pinned with
# AGENT_BROWSER_VERSION. CLI guides (skill-data/) are gilt-vendored into the
# own skill dir (skills/agent-browser/skill-data, gitignored); see that skill
# for agent usage.
AGENT_BROWSER_VERSION ?=
install-cli-agent-browser:
	@set -euo pipefail; \
	BIN_DIR="$(CURDIR)/bin"; mkdir -p "$$BIN_DIR"; \
	if [ -n "$(AGENT_BROWSER_VERSION)" ]; then \
		ver="$(AGENT_BROWSER_VERSION)"; ver="$${ver#v}"; \
	else \
		ver="$$(curl -fsSLI -o /dev/null -w '%{url_effective}' \
			"https://github.com/vercel-labs/agent-browser/releases/latest" \
			| sed -n 's#.*/releases/tag/##p' | tr -d 'v')"; \
	fi; \
	case "$$ver" in *[!0-9A-Za-z.-]*) echo "invalid agent-browser version: $$ver" >&2; exit 1;; esac; \
	[ -n "$$ver" ] || { echo "ERROR: could not resolve agent-browser version" >&2; exit 1; }; \
	case "$$(uname -s)" in Darwin) os=darwin;; Linux) os=linux;; *) echo "Unsupported OS: $$(uname -s)" >&2; exit 1;; esac; \
	case "$$(uname -m)" in x86_64|amd64) arch=x64;; arm64|aarch64) arch=arm64;; *) echo "Unsupported arch: $$(uname -m)" >&2; exit 1;; esac; \
	target="$$os-$$arch"; \
	if [ "$$os" = linux ] && { [ -f /etc/alpine-release ] || ldd --version 2>&1 | grep -qi musl; }; then target="linux-musl-$$arch"; fi; \
	url="https://github.com/vercel-labs/agent-browser/releases/download/v$$ver/agent-browser-$$target"; \
	echo "Downloading agent-browser v$$ver ($$target) — $$url"; \
	curl -fsSL "$$url" -o "$$BIN_DIR/agent-browser"; \
	chmod 0755 "$$BIN_DIR/agent-browser"; \
	echo "✅ agent-browser v$$ver ($$target) → $$BIN_DIR/agent-browser"; \
	"$$BIN_DIR/agent-browser" --version 2>&1 | head -n 3 || true; \
	echo "   Next (one-time): $$BIN_DIR/agent-browser install   # downloads Chromium"; \
	if ! echo "$$PATH" | tr ':' '\n' | grep -qx "$$BIN_DIR"; then echo "Add to PATH: export PATH=\"$$BIN_DIR:\$$PATH\""; fi

# ── ardia CLI (ardia-browser/plugins) — browser-control CLI → bin/.ardia-cli ─
# Drives the RUNNING Ardia desktop browser (real tabs/logins); never starts one.
# Deliberately does NOT use upstream apps/cli/install.sh: that one auto-dumps the
# agent skill globally (`ardia skills install --auto` → ~/.claude/skills/ardia
# etc.) on every install/update, edits shell rc PATH lines and links
# ~/.local/bin/ardia. Here: tarball + .sha256 verified, extracted to
# bin/.ardia-cli (layout bin/ardia, bin/ardia-libc.so, libexec/esbuild), symlink
# bin/ardia. Skill stays ours: gilt-vendored (see Giltfile.yaml ardia-browser
# entry); dump it per-repo on demand via `make ardia-skills-project`.
ARDIA_CLI_VERSION ?=
install-cli-ardia:
	@set -euo pipefail; \
	BIN_DIR="$(CURDIR)/bin"; mkdir -p "$$BIN_DIR"; \
	case "$$(uname -m)" in x86_64|amd64) plat=linux-x64;; aarch64|arm64) plat=linux-arm64;; *) echo "Unsupported arch: $$(uname -m)" >&2; exit 1;; esac; \
	if [ -n "$(ARDIA_CLI_VERSION)" ]; then \
		ver="$(ARDIA_CLI_VERSION)"; ver="$${ver#v}"; ver="$${ver#cli-v}"; \
		case "$$ver" in *[!0-9A-Za-z.-]*) echo "invalid ARDIA_CLI_VERSION: $$ver" >&2; exit 1;; esac; \
		url="https://github.com/ardia-browser/plugins/releases/download/cli-v$$ver/ardia-cli-$$ver-$$plat.tar.gz"; \
	else \
		pattern="https://github\\.com/ardia-browser/plugins/releases/download/cli-v[0-9a-z.-]*/ardia-cli-[0-9a-z.-]*-$$plat\\.tar\\.gz"; \
		url="$$(curl -fsSL "https://api.github.com/repos/ardia-browser/plugins/releases/latest" | grep -o "$$pattern" | head -n 1 || true)"; \
		if [ -z "$$url" ]; then \
			url="$$(curl -fsSL "https://api.github.com/repos/ardia-browser/plugins/releases?per_page=30" | grep -o "$$pattern" | head -n 1 || true)"; \
		fi; \
		[ -n "$$url" ] || { echo "ERROR: no ardia release ships the CLI for $$plat" >&2; exit 1; }; \
		ver="$${url##*/ardia-cli-}"; ver="$${ver%%-$$plat.tar.gz}"; \
	fi; \
	echo "ardia CLI $$ver ($$plat)"; \
	tmp="$$(mktemp -d)"; trap 'rm -rf "$$tmp"' EXIT INT TERM; \
	curl -fsSL "$$url" -o "$$tmp/ardia.tar.gz"; \
	curl -fsSL "$$url.sha256" | awk '{ print $$1; exit }' > "$$tmp/expect"; \
	echo "$$(cat "$$tmp/expect")  $$tmp/ardia.tar.gz" | sha256sum -c - >/dev/null \
		|| { echo "ERROR: sha256 mismatch for $$url" >&2; exit 1; }; \
	rm -rf "$$BIN_DIR/.ardia-cli"; mkdir -p "$$BIN_DIR/.ardia-cli"; \
	tar -xzf "$$tmp/ardia.tar.gz" -C "$$BIN_DIR/.ardia-cli" --strip-components=1 --no-same-owner "ardia-cli-$$ver" \
		|| { echo "ERROR: extraction failed" >&2; exit 1; }; \
	[ -x "$$BIN_DIR/.ardia-cli/bin/ardia" ] || { echo "ERROR: tarball has no bin/ardia" >&2; exit 1; }; \
	chmod 0755 "$$BIN_DIR/.ardia-cli/bin/ardia"; \
	ln -sfn ".ardia-cli/bin/ardia" "$$BIN_DIR/ardia"; \
	echo "✅ ardia CLI $$ver → $$BIN_DIR/ardia (→ .ardia-cli/bin/ardia)"; \
	"$$BIN_DIR/ardia" --version 2>&1 | head -n 2 || true; \
	echo "   No global skill was dumped (upstream install.sh NOT used)."; \
	echo "   Per-repo skill dump: make ardia-skills-project   Clean strays: make ardia-skills-global-clean"; \
	echo "   Claude sandbox: ardia browse binds a unix socket that seccomp blocks —"; \
	echo "   run ardia calls with dangerouslyDisableSandbox (excludedCommands is set but not honored, see .ai-files/memory-bank/docs/ardia-cli-skills-mcp-control.md)"; \
	if ! echo "$$PATH" | tr ':' '\n' | grep -qx "$$BIN_DIR"; then echo "Add to PATH: export PATH=\"$$BIN_DIR:\$$PATH\""; fi
	@$(MAKE) --no-print-directory ardia-sandbox-allow || true

uninstall-cli-ardia:
	@rm -rf "$(CURDIR)/bin/.ardia-cli"
	@rm -f "$(CURDIR)/bin/ardia"
	@echo "✅ ardia CLI removed (browser .deb untouched)"

# ── ardia browser (desktop app) — official .deb from ardia-browser/ardia ─────
# The CLI needs this RUNNING app (control switch on) to drive anything.
# Ubuntu 24.04+ (Pop!_OS) restricts AppImage user namespaces — .deb is the
# reliable path. Needs sudo once for apt. Updates: Ardia's built-in updater,
# or re-run this target. Pin with ARDIA_VERSION.
ARDIA_VERSION ?=
install-ardia-browser:
	@set -euo pipefail; \
	case "$$(uname -m)" in x86_64|amd64) arch=x64;; aarch64|arm64) arch=arm64;; *) echo "Unsupported arch: $$(uname -m)" >&2; exit 1;; esac; \
	if [ -n "$(ARDIA_VERSION)" ]; then \
		ver="$(ARDIA_VERSION)"; ver="$${ver#v}"; \
		url="https://github.com/ardia-browser/ardia/releases/download/v$$ver/Ardia-$$ver-linux-$$arch.deb"; \
	else \
		pattern="https://github\\.com/ardia-browser/ardia/releases/download/v[0-9][0-9a-z.-]*/Ardia-[0-9][0-9a-z.-]*-linux-$$arch\\.deb"; \
		url="$$(curl -fsSL "https://api.github.com/repos/ardia-browser/ardia/releases/latest" | grep -o "$$pattern" | head -n 1 || true)"; \
		[ -n "$$url" ] || { echo "ERROR: no linux-$$arch .deb in latest ardia release" >&2; exit 1; }; \
		ver="$${url##*/Ardia-}"; ver="$${ver%%-linux-$$arch.deb}"; \
	fi; \
	deb="$$(mktemp -d)/Ardia-$$ver-linux-$$arch.deb"; \
	echo "⬇️  Ardia $$ver ($$arch .deb)"; \
	curl -fsSL "$$url" -o "$$deb"; \
	echo "   Installing (sudo apt) — enter your password if asked"; \
	sudo apt-get install -y "$$deb"; \
	rm -rf "$$(dirname "$$deb")"; \
	echo "✅ Ardia browser $$ver installed"; \
	echo "   Next: launch Ardia, finish onboarding, enable Settings › Advanced › Let programs control Ardia"

# ── ardia skill dump control ─────────────────────────────────────────────────
# `ardia skills install` writes SKILL.md+references into agent dirs. Without
# --project it goes to the USER-global dir (~/.claude/skills/ardia ...) — that
# is the dump we avoid: the skill is gilt-vendored instead (vendor/skills/
# ardia-browser/ardia). This target places it in a PROJECT of your choice,
# for chosen agents only, without the cua-driver companion skill.
#   make ardia-skills-project                            # DIR=., TARGET=claude-code
#   make ardia-skills-project DIR=~/work/proj TARGETS="claude-code opencode"
ARDIA_SKILLS_DIR ?= .
ARDIA_SKILLS_TARGET ?= claude-code
ardia-skills-project:
	@set -euo pipefail; \
	command -v ardia >/dev/null 2>&1 || { \
		[ -x "$(CURDIR)/bin/ardia" ] && PATH="$(CURDIR)/bin:$$PATH" || { echo "ERROR: ardia not found — make install-cli-ardia" >&2; exit 1; }; }; \
	for t in $(TARGETS) $(ARDIA_SKILLS_TARGET); do \
		echo "→ $$t → $(abspath $(ARDIA_SKILLS_DIR))"; \
		( cd "$(ARDIA_SKILLS_DIR)" && ardia skills install --project --target "$$t" --no-cua ); \
	done; \
	echo "✅ ardia skill installed (--project, --no-cua — nothing global written)"

# Remove stray USER-global ardia skill dumps (only ardia's own, marked
# .ardia-skill). Removing is permanent: ardia never re-dumps into a folder the
# user deleted. Re-run after any accidental `ardia skills install`/`--auto`.
ARDIA_GLOBAL_SKILL_DIRS ?= $(HOME)/.claude/skills/ardia $(HOME)/.agents/skills/ardia $(HOME)/.config/opencode/skills/ardia $(HOME)/.cursor/skills/ardia
ardia-skills-global-clean:
	@set -euo pipefail; \
	found=0; \
	for d in $(ARDIA_GLOBAL_SKILL_DIRS); do \
		if [ -d "$$d" ] && [ -f "$$d/.ardia-skill" ]; then \
			rm -rf "$$d"; echo "removed $$d"; found=1; \
		elif [ -e "$$d" ]; then \
			echo "skip $$d (exists, not ardia's marked copy — review manually)"; \
		fi; \
	done; \
	[ "$$found" = 1 ] || echo "✅ no global ardia skill dumps found"

# ── ardia + Claude Code sandbox ──────────────────────────────────────────────
# Without this, sandboxed `ardia` commands die with EROFS. Two dirs needed:
#   ~/.local/share/ardia — CLI home (locks, usage.json, cua-driver skills)
#   ~/.config/ardia      — CLI dataRoot = webuiDataDir() (Browse/<session-key>/
#                          *.log|*.lock|*.sock daemon sessions, Scripts/, Notes/,
#                          Telemetry/) — NOT ardia-gpui, which is the browser's
#                          own Chromium profile and must stay sandbox-readonly.
# Merges — never replaces — sandbox.filesystem.allowWrite and
# sandbox.network.allowedDomains in the user's settings.json (follows the
# ~/.claude/settings.json symlink to its real file). Idempotent; one-time
# backup before first change; takes effect at the NEXT Claude session start.
ARDIA_SANDBOX_WRITE_PATHS ?= ~/.local/share/ardia ~/.config/ardia
ARDIA_SANDBOX_DOMAINS ?= release-assets.githubusercontent.com
# `ardia browse` spawns a daemon that opens TCP to the browser's DevTools
# port — a sandboxed command's private network namespace can never reach it
# (allowLocalPorts is macOS-only), so ardia invocations must run OUTSIDE the
# sandbox via excludedCommands (still permission-gated). Three spellings cover
# PATH, repo-relative and ./-relative invocation.
ARDIA_SANDBOX_EXCLUDES ?= "Bash(ardia *)" "Bash(bin/ardia *)" "Bash(./bin/ardia *)"
ardia-sandbox-allow:
	@set -euo pipefail; \
	SETTINGS="$$(readlink -f "$$HOME/.claude/settings.json" 2>/dev/null || echo "$$HOME/.claude/settings.json")"; \
	[ -f "$$SETTINGS" ] || { echo "⚠️  no settings file at $$SETTINGS — skipping sandbox config"; exit 0; }; \
	command -v jq >/dev/null 2>&1 || { echo "⚠️  jq not found — merge ARDIA_SANDBOX_WRITE_PATHS into sandbox.filesystem.allowWrite, ARDIA_SANDBOX_DOMAINS into sandbox.network.allowedDomains and ARDIA_SANDBOX_EXCLUDES into sandbox.excludedCommands (all defined in this Makefile) in $$SETTINGS manually"; exit 0; }; \
	changed=0; \
	for p in $(ARDIA_SANDBOX_WRITE_PATHS); do \
		if ! jq -e --arg p "$$p" '(.sandbox.filesystem.allowWrite // []) | index($$p)' "$$SETTINGS" >/dev/null; then \
			[ -f "$$SETTINGS.ardia-bak" ] || cp -p "$$SETTINGS" "$$SETTINGS.ardia-bak"; \
			mode="$$(stat -c %a "$$SETTINGS")"; tmp="$$(mktemp)"; \
			jq --arg p "$$p" '.sandbox.filesystem.allowWrite = (((.sandbox.filesystem.allowWrite // []) + [$$p]) | unique)' "$$SETTINGS" > "$$tmp"; \
			mv "$$tmp" "$$SETTINGS" && chmod "$$mode" "$$SETTINGS"; \
			echo "✅ sandbox.filesystem.allowWrite += $$p  ($$SETTINGS)"; \
			changed=1; \
		fi; \
	done; \
	for d in $(ARDIA_SANDBOX_DOMAINS); do \
		if ! jq -e --arg d "$$d" '(.sandbox.network.allowedDomains // []) | index($$d)' "$$SETTINGS" >/dev/null; then \
			[ -f "$$SETTINGS.ardia-bak" ] || cp -p "$$SETTINGS" "$$SETTINGS.ardia-bak"; \
			mode="$$(stat -c %a "$$SETTINGS")"; tmp="$$(mktemp)"; \
			jq --arg d "$$d" '.sandbox.network.allowedDomains = (((.sandbox.network.allowedDomains // []) + [$$d]) | unique)' "$$SETTINGS" > "$$tmp"; \
			mv "$$tmp" "$$SETTINGS" && chmod "$$mode" "$$SETTINGS"; \
			echo "✅ sandbox.network.allowedDomains += $$d  ($$SETTINGS)"; \
			changed=1; \
		fi; \
	done; \
	for e in $(ARDIA_SANDBOX_EXCLUDES); do \
		if ! jq -e --arg e "$$e" '(.sandbox.excludedCommands // []) | index($$e)' "$$SETTINGS" >/dev/null; then \
			[ -f "$$SETTINGS.ardia-bak" ] || cp -p "$$SETTINGS" "$$SETTINGS.ardia-bak"; \
			mode="$$(stat -c %a "$$SETTINGS")"; tmp="$$(mktemp)"; \
			jq --arg e "$$e" '.sandbox.excludedCommands = (((.sandbox.excludedCommands // []) + [$$e]) | unique)' "$$SETTINGS" > "$$tmp"; \
			mv "$$tmp" "$$SETTINGS" && chmod "$$mode" "$$SETTINGS"; \
			echo "✅ sandbox.excludedCommands += $$e  ($$SETTINGS)"; \
			changed=1; \
		fi; \
	done; \
	[ "$$changed" = 1 ] && echo "   Takes effect at the NEXT Claude session start (backup: $$SETTINGS.ardia-bak)" \
		|| echo "✅ sandbox config already has the ardia entries — nothing to do"

install-cli-commandcode:
	"$(HOME)/.nvm/versions/node/$(DEF_NODE)/bin/npm" install -g command-code
	@$(MAKE) --no-print-directory _install-node-wrapper TOOL=commandcode NODE=$(DEF_NODE)

install-grok-amd64:
	@set -e; \
	VERSION="$${VERSION:-$$(curl -fsSL https://x.ai/cli/stable)}"; \
	PLATFORM="linux-x86_64"; \
	BIN_DIR="$$HOME/ai-files/bin"; \
	mkdir -p "$$BIN_DIR"; \
	URL="https://x.ai/cli/grok-$$VERSION-$$PLATFORM"; \
	echo "Installing Grok $$VERSION ($$PLATFORM)..."; \
	curl -fsSL "$$URL" -o "$$BIN_DIR/grok"; \
	chmod +x "$$BIN_DIR/grok"; \
	ln -sf grok "$$BIN_DIR/agent"; \
	echo "Installed to $$BIN_DIR/grok"; \
	if ! echo "$$PATH" | tr ':' '\n' | grep -qx "$$BIN_DIR"; then \
		echo ''; \
		echo 'Add to PATH:'; \
		echo '  export PATH="$$HOME/dotfiles/bin:$$PATH"'; \
	fi

install-rtk:
	@set -euo pipefail; \
	TAG="$$(curl -fsSLI -o /dev/null -w '%{url_effective}' \
		"https://github.com/rtk-ai/rtk/releases/latest" | sed -n 's#.*/releases/tag/##p')"; \
	echo "Latest rtk release: $$TAG"; \
	BIN_DIR="$$HOME/ai-files/bin"; \
	mkdir -p "$$BIN_DIR"; \
	case "$$(uname -s)" in \
		Darwin) OS=apple-darwin ;; \
		Linux)  OS=unknown-linux-musl ;; \
		*) echo "ERROR: unsupported os: $$(uname -s)"; exit 1 ;; \
	esac; \
	case "$$(uname -m)" in \
		x86_64|amd64) ARCH=x86_64 ;; \
		arm64|aarch64) ARCH=aarch64; [ "$$OS" != "apple-darwin" ] && OS=unknown-linux-gnu ;; \
		*) echo "ERROR: unsupported arch: $$(uname -m)"; exit 1 ;; \
	esac; \
	TARGET="$$ARCH-$$OS"; \
	ARCHIVE="rtk-$$TARGET.tar.gz"; \
	URL="https://github.com/rtk-ai/rtk/releases/download/$$TAG/$$ARCHIVE"; \
	echo "Downloading $$ARCHIVE ($$TARGET)..."; \
	tmp="$$(mktemp -d)"; \
	curl -fsSL "$$URL" -o "$$tmp/$$ARCHIVE"; \
	tar -xzf "$$tmp/$$ARCHIVE" -C "$$tmp"; \
	RTK_BIN="$$(find "$$tmp" -type f -name rtk -print -quit)"; \
	if [ -z "$$RTK_BIN" ]; then echo "ERROR: rtk binary not found in $$ARCHIVE"; exit 1; fi; \
	mv "$$RTK_BIN" "$$BIN_DIR/rtk"; \
	chmod +x "$$BIN_DIR/rtk"; \
	rm -rf "$$tmp"; \
	echo "✅ Installed rtk $$TAG ($$TARGET) to $$BIN_DIR/rtk"; \
	if ! echo "$$PATH" | tr ':' '\n' | grep -qx "$$BIN_DIR"; then \
		echo ''; \
		echo 'Add to PATH:'; \
		echo "  export PATH=\"$$BIN_DIR:\$$PATH\""; \
	fi

## rtk enablement — install rtk first (`make install-rtk`), then enable per agent.
## rtk is a CLI proxy, NOT an MCP server; `rtk init` writes each agent's
## hook/plugin/rules files itself.
## Needs rtk >= 1.x for opencode v2: older releases install a V1-only plugin
## (named export, `tool.execute.before` return object) that v2 rejects
## ("Plugin must export a default definition"); 1.x ships a dual V1+V2
## plugin (default export with `id` + `setup()`, permission-aware rewrite
## via `rtk hook opencode`, no Bun/`which` dependency). 1.3.0 verified 2026-11-30.
## Per-agent scope (rtk-enforced):
##   Claude   - global hook (rtk-enable-claude) OR local CLAUDE.md instructions
##   OpenCode - global plugin ONLY, at ~/.config/opencode/plugins/rtk.ts (no local mode;
##              auto-discovered — never list it in opencode.json `plugins`)
##   Kilo     - project-scoped rules ONLY (no global mode)
##   zcode    - NOT supported by rtk

_rtk-require:
	@command -v rtk >/dev/null 2>&1 || { \
		echo "ERROR: rtk not found on PATH."; \
		echo "Install with: make install-rtk"; \
		echo "Or: curl -fsSL https://raw.githubusercontent.com/rtk-ai/rtk/refs/heads/master/install.sh | sh"; \
		exit 1; \
	}

# --- per-agent enable (best/default mode) ---
# Claude Code: native PreToolUse hook (global). --auto-patch = non-interactive settings.json patch.
rtk-enable-claude: _rtk-require
	RTK_TELEMETRY_DISABLED=1 rtk init -g --auto-patch < /dev/null

# OpenCode: dual V1+V2 TS plugin (global-only in rtk).
# Installs ~/.config/opencode/plugins/rtk.ts; auto-discovered, no config entry needed.
rtk-enable-opencode: _rtk-require
	RTK_TELEMETRY_DISABLED=1 rtk init -g --opencode < /dev/null

# Kilo Code: project-scoped rules file at .kilocode/rules/rtk-rules.md (its only mode).
rtk-enable-kilocode: _rtk-require
	RTK_TELEMETRY_DISABLED=1 rtk init --agent kilocode < /dev/null

# rtk has no zcode integration (not in `rtk init --agent`). Informational no-op.
rtk-enable-zcode:
	@echo "rtk does not support zcode (not in its 'rtk init --agent' list). Skipping."

# --- aggregates ---
# Global/automatic mode for all supported agents (Claude hook + OpenCode plugin + Kilo rules).
rtk-enable: rtk-enable-claude rtk-enable-opencode rtk-enable-kilocode
	@echo "✅ rtk enabled (global/auto): Claude hook, OpenCode plugin, Kilo Code rules."
	@echo "   Restart your agents to activate."

# Local/project mode for agents that support it (Claude CLAUDE.md instructions + Kilo rules).
# OpenCode has no local mode; zcode is unsupported.
rtk-enable-local: _rtk-require
	RTK_TELEMETRY_DISABLED=1 rtk init < /dev/null
	RTK_TELEMETRY_DISABLED=1 rtk init --agent kilocode < /dev/null
	@echo "✅ rtk enabled (local): Claude CLAUDE.md instructions + .rtk/filters.toml + Kilo Code rules."
	@echo "   OpenCode has no local mode; zcode is unsupported."

# Global disable: removes the global Claude hook + RTK.md + settings.json entry.
rtk-disable: _rtk-require
	RTK_TELEMETRY_DISABLED=1 rtk init -g --uninstall < /dev/null
	@echo "✅ rtk disabled (global)."

# Local disable: rtk refuses local uninstall ("manually remove RTK from CLAUDE.md"),
# so remove project artifacts by hand. Strips the <!-- rtk-instructions --> block.
rtk-disable-local:
	@if [ -f CLAUDE.md ]; then \
		sed -i '/<!-- rtk-instructions /,/<!-- \/rtk-instructions -->/d' CLAUDE.md; \
	fi
	@rm -rf .rtk
	@rm -f .kilocode/rules/rtk-rules.md
	@echo "✅ rtk disabled (local): stripped CLAUDE.md block, removed .rtk/ and .kilocode/rules/rtk-rules.md."

## graphify enablement — install graphify first (`make install-graphify`), then enable per agent.
## graphify registers the /graphify skill into each platform's config dir via
## `graphify install --platform <p>` (PyPI package `graphifyy`, CLI command `graphify`).
## Needs graphifyy >= 0.9.75 for opencode v2 (dual V1+V2 plugin with default
## export; older releases ship V1-only and pollute the CWD with
## .opencode/plugins/graphify.js on a global install). 0.9.124 verified 2026-11-30.
## The v2 plugin is auto-discovered from <dir>/plugins/ — never list the bare
## path ".opencode/plugins/graphify.js" in opencode.json (v2 reads a bare path
## as an npm package name and fails to install it); the installer removes that
## stale entry itself.
## Per-agent scope:
##   Claude   - global skill via `graphify install --platform claude`
##   OpenCode - global skill + global plugin via `graphify install --platform opencode`
##              (skill → ~/.config/opencode/skills/graphify,
##               plugin → ~/.config/opencode/plugins/graphify.js)
##   Kilo     - global skill via `graphify install --platform kilo`   (rtk names this "kilocode")
##   zcode    - NOT supported by graphify (not in its --platform list)

_graphify-require:
	@command -v graphify >/dev/null 2>&1 || { \
		echo "ERROR: graphify not found on PATH."; \
		echo "Install with: make install-graphify"; \
		echo "Or: uv tool install graphifyy   (or: pipx install graphifyy)"; \
		exit 1; \
	}

# --- per-agent enable (global/user mode; copies the /graphify skill) ---
# Claude Code: skill copied to ~/.claude/skills/graphify.
graphify-enable-claude: _graphify-require
	graphify install --platform claude < /dev/null

# OpenCode: global skill + global dual V1+V2 plugin (auto-discovered, no config entry).
# Refresh after every `make install-graphify` — the skill carries a version stamp
# and a stale one warns on every graphify run.
graphify-enable-opencode: _graphify-require
	graphify install --platform opencode < /dev/null

# Kilo Code: skill copied to the kilo config dir (graphify platform name is "kilo").
graphify-enable-kilocode: _graphify-require
	graphify install --platform kilo < /dev/null

# graphify has no zcode integration (zcode not in its --platform list). Informational no-op.
graphify-enable-zcode:
	@echo "graphify does not support zcode (not in its --platform list). Skipping."

# --- aggregates ---
# Global/user mode: install the /graphify skill for every supported agent.
graphify-enable: graphify-enable-claude graphify-enable-opencode graphify-enable-kilocode
	@echo "✅ graphify enabled (global): Claude, OpenCode, Kilo Code skills installed."
	@echo "   Restart your agents, then run /graphify . in a project."

# Project-local mode: install the skill into THIS repo (--project), so it can be committed/shared.
graphify-enable-local: _graphify-require
	graphify install --platform claude --project < /dev/null
	graphify install --platform opencode --project < /dev/null
	graphify install --platform kilo --project < /dev/null
	@echo "✅ graphify enabled (project-local): skills written under the current repo."

# --- disable ---
# graphify uninstall removes the skill from ALL detected platforms (global + project) at once.
graphify-disable: _graphify-require
	graphify uninstall < /dev/null
	@echo "✅ graphify disabled (uninstalled from all detected platforms)."

# Same, and also delete the built graphify-out/ graph artifacts.
graphify-disable-purge: _graphify-require
	graphify uninstall --purge < /dev/null
	@echo "✅ graphify disabled + graphify-out/ purged."

install-cli-reasonix:
	@set -euo pipefail; \
	TAG="$$(curl -fsSLI -o /dev/null -w '%{url_effective}' \
		"https://github.com/esengine/DeepSeek-Reasonix/releases/latest" | sed -n 's#.*/releases/tag/##p')"; \
	echo "Latest DeepSeek-Reasonix release: $$TAG"; \
	BIN_DIR="$(CURDIR)/bin"; \
	mkdir -p "$$BIN_DIR"; \
	ARCHIVE="reasonix-linux-amd64.tar.gz"; \
	URL="https://github.com/esengine/DeepSeek-Reasonix/releases/download/$$TAG/$$ARCHIVE"; \
	echo "Downloading $$ARCHIVE from $$TAG..."; \
	tmp="$$(mktemp -d)"; \
	curl -fsSL "$$URL" -o "$$tmp/$$ARCHIVE"; \
	tar -xzf "$$tmp/$$ARCHIVE" -C "$$tmp"; \
	REASONIX_BIN="$$(find "$$tmp" -type f -name reasonix -print -quit)"; \
	if [ -z "$$REASONIX_BIN" ]; then echo "ERROR: reasonix binary not found in $$ARCHIVE"; exit 1; fi; \
	mv "$$REASONIX_BIN" "$$BIN_DIR/reasonix"; \
	chmod +x "$$BIN_DIR/reasonix"; \
	rm -rf "$$tmp"; \
	echo "✅ Installed reasonix $$TAG to $$BIN_DIR/reasonix"

# Ensure ~/.reasonix/config.toml is a symlink to ~/keyfiles/dotreasonix/config.toml.
# If the config is absent, or is not a link pointing to the keyfiles copy, the
# existing file is backed up to config.toml.bak and the link is (re)created.
config-reasonix:
	@set -euo pipefail; \
	RZ_HOME="$(HOME)/.reasonix"; \
	CONFIG="$$RZ_HOME/config.toml"; \
	SOURCE="$(HOME)/keyfiles/dotreasonix/config.toml"; \
	if [ -L "$$CONFIG" ] && [ "$$(readlink -f "$$CONFIG")" = "$$(readlink -f "$$SOURCE")" ]; then \
		echo "✅ reasonix config already links to $$SOURCE"; \
	elif [ -e "$$CONFIG" ] || [ -L "$$CONFIG" ]; then \
		mv "$$CONFIG" "$$CONFIG.bak"; \
		echo "Backed up previous config to $$CONFIG.bak"; \
		ln -s "$$SOURCE" "$$CONFIG"; \
		echo "✅ Created symlink: $$CONFIG -> $$SOURCE"; \
	else \
		mkdir -p "$$RZ_HOME"; \
		ln -s "$$SOURCE" "$$CONFIG"; \
		echo "✅ Created symlink: $$CONFIG -> $$SOURCE"; \
	fi

# OpenCode config files managed as symlinks: ~/.config/opencode/<name> -> ~/keyfiles/dotopencode/<name>.
# Extend this list to manage additional files; the config-opencode target loops over it.
# OMO (oh-my-opencode-slim) config is NOT here: it is versioned in this repo under
# config/opencode/oh-my-opencode/ and linked in the second loop below.
OPENCODE_CONFIG_FILES ?= opencode.jsonc tui.json

# Ensure each file in ~/.config/opencode/ is a symlink to ~/keyfiles/dotopencode/<name>.
# - If the keyfiles source exists: an existing target (file or wrong link) is backed
#   up to <name>.bak, then linked (reasonix behavior).
# - If the keyfiles source is absent but a real file exists at the target: that file
#   is MIGRATED into ~/keyfiles/dotopencode/<name> and linked back (first-run friendly).
config-opencode:
	@set -euo pipefail; \
	OC_HOME="$(HOME)/.config/opencode"; \
	SRC_DIR="$(HOME)/keyfiles/dotopencode"; \
	mkdir -p "$$OC_HOME" "$$SRC_DIR"; \
	link_one() { \
		name="$$1"; src_dir="$$2"; \
		CONFIG="$$OC_HOME/$$name"; \
		SOURCE="$$src_dir/$$name"; \
		if [ -L "$$CONFIG" ] && [ "$$(readlink -f "$$CONFIG")" = "$$(readlink -f "$$SOURCE")" ]; then \
			echo "✅ opencode $$name already links to $$SOURCE"; \
		elif [ ! -e "$$SOURCE" ] && [ -f "$$CONFIG" ] && [ ! -L "$$CONFIG" ]; then \
			mv "$$CONFIG" "$$SOURCE"; \
			ln -s "$$SOURCE" "$$CONFIG"; \
			echo "✅ Migrated $$name into $$SOURCE and linked $$CONFIG -> $$SOURCE"; \
		else \
			if [ -e "$$CONFIG" ] || [ -L "$$CONFIG" ]; then \
				mv "$$CONFIG" "$$CONFIG.bak"; \
				echo "Backed up previous $$name to $$CONFIG.bak"; \
			fi; \
			ln -s "$$SOURCE" "$$CONFIG"; \
			echo "✅ Created symlink: $$CONFIG -> $$SOURCE"; \
		fi; \
	}; \
	for name in $(OPENCODE_CONFIG_FILES); do link_one "$$name" "$$SRC_DIR"; done; \
	OMO_SRC="$(CURDIR)/config/opencode/oh-my-opencode"; \
	for name in oh-my-opencode-slim.jsonc oh-my-opencode-slim; do link_one "$$name" "$$OMO_SRC"; done

install-gemini-cli:
	"$(HOME)/.nvm/versions/node/$(DEF_NODE)/bin/npm" install -g @google/gemini-cli
	@$(MAKE) --no-print-directory _install-node-wrapper TOOL=gemini NODE=$(DEF_NODE)

install-mcp-memory-service:
	pipx upgrade mcp-memory-service || pipx install mcp-memory-service
	pipx inject mcp-memory-service onnxruntime
	@$(MAKE) --no-print-directory check-mcp SERVER=repo-memory

install-mcp-ssh-manager:
	"$(HOME)/.nvm/versions/node/$(DEF_NODE)/bin/npm" install -g mcp-ssh-manager
	@$(MAKE) --no-print-directory _install-node-wrapper TOOL=mcp-ssh-manager NODE=$(DEF_NODE)
	@$(MAKE) --no-print-directory check-mcp SERVER=ssh-manager

install-mcp-jira:
	pipx upgrade mcp-atlassian || pipx install "mcp-atlassian[wpad]"
	@$(MAKE) --no-print-directory check-mcp CMD="mcp-atlassian"

install-cli-obsidian:
	@set -e; \
	SRC="$(PWD)/bin/wrappers/obsidian"; \
	DST="$(HOME)/.local/bin/obsidian"; \
	if [ ! -f "$$SRC" ]; then \
		echo "Error: Source file not found: $$SRC"; \
		exit 1; \
	fi; \
	chmod +x "$$SRC"; \
	mkdir -p "$(HOME)/.local/bin"; \
	if [ -L "$$DST" ]; then \
		echo "Removing existing symlink: $$DST"; \
		rm "$$DST"; \
	elif [ -e "$$DST" ]; then \
		echo "Replacing existing file: $$DST"; \
		rm "$$DST"; \
	fi; \
	ln -s "$$SRC" "$$DST"; \
	echo "✅ Created symlink: $$DST -> $$SRC"

install-cli-to-local-bin:
	@set -e; \
	SRC="$(PWD)/bin/ai-files"; \
	DST="$(HOME)/.local/bin/ai-files"; \
	if [ ! -f "$$SRC" ]; then \
		echo "Error: Source file not found: $$SRC"; \
		exit 1; \
	fi; \
	mkdir -p "$(HOME)/.local/bin"; \
	if [ -L "$$DST" ]; then \
		echo "Removing existing symlink: $$DST"; \
		rm "$$DST"; \
	elif [ -e "$$DST" ]; then \
		echo "Error: $$DST exists and is not a symlink"; \
		exit 1; \
	fi; \
	ln -s "$$SRC" "$$DST"; \
	echo "✅ Created symlink: $$DST -> $$SRC"

## check-versions — report installed vs latest for every tool provisioned
## by install-* targets (CLIs, MCP servers, console tools, desktop apps).
## Network report only — never installs anything; exit 0 unless the script itself fails.
## ARGS=--upgrade also prints a copy-paste list of upgrade commands after the table.
check-versions:
	@python3 bin/ai-files-versions $(ARGS)

## update-versions — check-versions + copy-paste upgrade command list (= --upgrade)
update-versions:
	@python3 bin/ai-files-versions --upgrade

## check-mcp — lightweight MCP validation: spawn each .mcp.json server, send
## JSON-RPC initialize, expect a valid response. Args: SERVER=<name> (one
## registered server), CMD='<command>' (ad-hoc, e.g. unregistered jira server).
## Exit 1 if any checked server fails → safe as a post-install gate.
check-mcp:
	@python3 bin/ai-files-mcp-check $(if $(SERVER),SERVER=$(SERVER),) $(if $(CMD),CMD="$(CMD)",)

## Release management

release:
	@echo "🔄 Building release..."
	make magic
	@echo ""
	@echo "📦 Creating release archive..."
	@RELEASE_DATE=$$(date +%Y.%m.%d); \
	RELEASE_NAME="ai-files-$$RELEASE_DATE"; \
	RELEASE_TAG="$$RELEASE_DATE"; \
	RELEASE_ZIP="$$RELEASE_NAME.zip"; \
	echo "Release: $$RELEASE_NAME"; \
	echo "Tag: $$RELEASE_TAG"; \
	cd dist && zip -qr "../$$RELEASE_ZIP" . && cd ..; \
	echo "✅ Created archive: $$RELEASE_ZIP"; \
	echo ""; \
	echo "🏷️  Creating git tag $$RELEASE_TAG..."; \
	if git rev-parse "$$RELEASE_TAG" >/dev/null 2>&1; then \
		echo "Warning: Tag $$RELEASE_TAG already exists, skipping tag creation"; \
	else \
		git tag -a "$$RELEASE_TAG" -m "Release $$RELEASE_NAME"; \
		git push origin "$$RELEASE_TAG"; \
		echo "✅ Tag created and pushed: $$RELEASE_TAG"; \
	fi; \
	echo ""; \
	echo "📤 Creating GitHub release..."; \
	if gh release view "$$RELEASE_TAG" >/dev/null 2>&1; then \
		echo "Release already exists, uploading asset..."; \
		gh release upload "$$RELEASE_TAG" "$$RELEASE_ZIP" --clobber; \
	else \
		gh release create "$$RELEASE_TAG" \
			--title "$$RELEASE_NAME" \
			--generate-notes \
			"$$RELEASE_ZIP"; \
	fi; \
	echo "✅ Release created: $$RELEASE_TAG"; \
	echo ""; \
	echo "🎉 Release complete!"; \
	echo "   Archive: $$RELEASE_ZIP"; \
	echo "   Tag: $$RELEASE_TAG"; \
	echo "   URL: $$(gh release view $$RELEASE_TAG --json url -q .url)"

install-cli-prime-agent:
	@set -eu; \
	PRIME_AGENT_DOWNLOAD_BASE_URL="$${PRIME_AGENT_DOWNLOAD_BASE_URL:-https://pub-728493de92a943e2a9b2d17b4719f318.r2.dev}"; \
	PRIME_AGENT_RELEASE_CHANNEL="$${PRIME_AGENT_RELEASE_CHANNEL:-stable}"; \
	PRIME_AGENT_PACKAGE="$${PRIME_AGENT_PACKAGE:-prime-agent}"; \
	PRIME_AGENT_CMD="$${PRIME_AGENT_CMD:-prime-agent}"; \
	command -v curl >/dev/null 2>&1 || { echo "error: curl is required"; exit 1; }; \
	command -v sha256sum >/dev/null 2>&1 || { echo "error: sha256sum is required"; exit 1; }; \
	command -v npm >/dev/null 2>&1 || { echo "error: npm is required"; exit 1; }; \
	command -v node >/dev/null 2>&1 || { echo "error: Node.js >= 20.6.0 is required"; exit 1; }; \
	node -e 'const [a,b,c]=process.versions.node.split(".").map(Number); process.exit(a > 20 || (a === 20 && (b > 6 || (b === 6 && c >= 0))) ? 0 : 1)' \
		|| { echo "error: Node.js >= 20.6.0 is required; found $$(node --version)"; exit 1; }; \
	tmp_dir="$$(mktemp -d)"; \
	trap 'rm -rf "$$tmp_dir"' EXIT INT TERM; \
	base_url="$${PRIME_AGENT_DOWNLOAD_BASE_URL%/}"; \
	channel="$${PRIME_AGENT_RELEASE_CHANNEL}"; \
	echo "Resolving Prime Agent $$channel release..."; \
	version="$$(curl -fsSL "$$base_url/$$channel" | tr -d '[:space:]')"; \
	version="$${version#v}"; \
	test -n "$$version" || { echo "error: could not resolve Prime Agent version"; exit 1; }; \
	case "$$version" in \
		*[!0-9A-Za-z.-]*) echo "error: invalid Prime Agent version: $$version"; exit 1 ;; \
	esac; \
	tarball="$$(printf '%s-%s.tgz' "$${PRIME_AGENT_PACKAGE}" "$$version")"; \
	release_url="$$base_url/releases/v$$version"; \
	echo "Downloading Prime Agent v$$version..."; \
	curl -fsSL "$$release_url/SHA256SUMS" -o "$$tmp_dir/SHA256SUMS"; \
	curl -fsSL "$$release_url/$$tarball" -o "$$tmp_dir/$$tarball"; \
	awk -v file="$$tarball" '$$2 == file { print; found=1; exit } END { if (!found) exit 1 }' \
		"$$tmp_dir/SHA256SUMS" > "$$tmp_dir/SHA256SUMS.selected" \
		|| { echo "error: checksum for $$tarball not found"; exit 1; }; \
	(cd "$$tmp_dir" && sha256sum -c SHA256SUMS.selected); \
	echo "Installing Prime Agent v$$version..."; \
	PRIME_AGENT_BOOTSTRAP_TOOLS_ON_INSTALL=1 \
	PRIME_AGENT_BOOTSTRAP_KERNEL_ON_INSTALL=1 \
	PRIME_AGENT_INSTALL_UV=0 \
	"$(HOME)/.nvm/versions/node/$(DEF_NODE)/bin/npm" install -g --no-fund --no-audit --loglevel=error --progress=false "$$tmp_dir/$$tarball"; \
	$(MAKE) --no-print-directory _install-node-wrapper TOOL=prime-agent NODE=$(DEF_NODE); \
	echo "Prime Agent installed: $$(command -v "$${PRIME_AGENT_CMD}" || true)"

install-cli-pi-agent:
	@set -eu; \
	MAKEFILE_DIR="$$(cd "$$(dirname "$$(realpath "$(lastword $(MAKEFILE_LIST))")")" && pwd)"; \
	INSTALL_DIR="$$MAKEFILE_DIR/bin"; \
	OS="$$(uname -s | tr '[:upper:]' '[:lower:]')"; \
	ARCH="$$(uname -m)"; \
	case "$$OS/$$ARCH" in \
		darwin/arm64)  ASSET="pi-darwin-arm64.tar.gz" ;; \
		darwin/x86_64) ASSET="pi-darwin-x64.tar.gz" ;; \
		linux/x86_64)  ASSET="pi-linux-x64.tar.gz" ;; \
		linux/aarch64) ASSET="pi-linux-arm64.tar.gz" ;; \
		*) ASSET="" ;; \
	esac; \
	TAG="$$(curl -fsSLI -o /dev/null -w '%{url_effective}' \
		"https://github.com/badlogic/pi-mono/releases/latest" | sed -n 's#.*/releases/tag/##p')"; \
	if [ -n "$$ASSET" ] && command -v curl >/dev/null 2>&1; then \
		echo "Installing Pi binary ($$ASSET)..."; \
		TMP="$$(mktemp -d)"; \
		trap 'rm -rf "$$TMP"' EXIT; \
		if curl -fsSL \
			"https://github.com/badlogic/pi-mono/releases/latest/download/$$ASSET" \
			-o "$$TMP/pi.tar.gz"; then \
			mkdir -p "$$INSTALL_DIR"; \
			tar -xzf "$$TMP/pi.tar.gz" -C "$$TMP"; \
			if [ -d "$$TMP/pi" ]; then \
				PI_SRC="$$TMP/pi"; \
			else \
				PI_SRC="$$TMP"; \
			fi; \
			install -m 0755 "$$PI_SRC/pi" "$$INSTALL_DIR/pi"; \
			for wasm in "$$PI_SRC"/*.wasm; do \
				if [ -f "$$wasm" ]; then \
					cp -a "$$wasm" "$$INSTALL_DIR/"; \
				fi; \
			done; \
			printf '%s\n' "$$TAG" > "$$INSTALL_DIR/.pi-version"; \
			echo "Installed: $$INSTALL_DIR/pi ($$TAG)"; \
			exit 0; \
		fi; \
		echo "Binary unavailable, falling back to official installer..."; \
	fi;

### Orchestration


install-opencode-ohmy-slim:
	bunx oh-my-opencode-slim@latest install



### tools

install-console-ast-grep:
	@set -euo pipefail; \
	MAKEFILE_DIR="$$(cd "$$(dirname "$$(realpath "$(lastword $(MAKEFILE_LIST))")")" && pwd)"; \
	BIN_DIR="$$MAKEFILE_DIR/bin"; mkdir -p "$$BIN_DIR"; \
	LATEST_VERSION=$$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/ast-grep/ast-grep/releases/latest" | sed -n 's#.*/releases/tag/##p'); \
	echo "Downloading ast-grep version $$LATEST_VERSION..."; \
	mkdir -p /tmp/ast-grep; \
	curl -sLo /tmp/ast-grep/ast-grep.zip "https://github.com/ast-grep/ast-grep/releases/download/$$LATEST_VERSION/app-x86_64-unknown-linux-gnu.zip"; \
	cd /tmp/ast-grep && unzip -o ast-grep.zip; \
	mv /tmp/ast-grep/ast-grep "$$BIN_DIR/"; \
	mv /tmp/ast-grep/sg "$$BIN_DIR/"; \
	chmod +x "$$BIN_DIR/ast-grep" "$$BIN_DIR/sg"; \
	rm -rf /tmp/ast-grep; \
	echo "ast-grep installed successfully to $$BIN_DIR"

install-console-ripgrep:
	@set -euo pipefail; \
	MAKEFILE_DIR="$$(cd "$$(dirname "$$(realpath "$(lastword $(MAKEFILE_LIST))")")" && pwd)"; \
	BIN_DIR="$$MAKEFILE_DIR/bin"; mkdir -p "$$BIN_DIR"; \
	LATEST_VERSION=$$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/BurntSushi/ripgrep/releases/latest" | sed -n 's#.*/releases/tag/##p'); \
	echo "Downloading ripgrep version $$LATEST_VERSION..."; \
	tmp="$$(mktemp -d)"; trap 'rm -rf "$$tmp"' EXIT INT TERM; \
	curl -fsSL "https://github.com/BurntSushi/ripgrep/releases/download/$$LATEST_VERSION/ripgrep-$$LATEST_VERSION-x86_64-unknown-linux-musl.tar.gz" -o "$$tmp/rg.tar.gz"; \
	tar -xzf "$$tmp/rg.tar.gz" -C "$$tmp"; \
	RG_BIN="$$(find "$$tmp" -type f -name rg -print -quit)"; \
	test -n "$$RG_BIN" || { echo "rg binary not found in archive" >&2; exit 1; }; \
	install -m 0755 "$$RG_BIN" "$$BIN_DIR/rg"; \
	echo "ripgrep $$LATEST_VERSION installed successfully to $$BIN_DIR/rg"

install-console-tgrep:
	@set -euo pipefail; \
	MAKEFILE_DIR="$$(cd "$$(dirname "$$(realpath "$(lastword $(MAKEFILE_LIST))")")" && pwd)"; \
	BIN_DIR="$$MAKEFILE_DIR/bin"; mkdir -p "$$BIN_DIR"; \
	LATEST_VERSION=$$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/microsoft/tgrep/releases/latest" | sed -n 's#.*/releases/tag/##p'); \
	echo "Downloading tgrep version $$LATEST_VERSION..."; \
	tmp="$$(mktemp -d)"; trap 'rm -rf "$$tmp"' EXIT INT TERM; \
	curl -fsSL "https://github.com/microsoft/tgrep/releases/download/$$LATEST_VERSION/tgrep-$$LATEST_VERSION-x86_64-unknown-linux-musl.tar.gz" -o "$$tmp/tg.tar.gz"; \
	tar -xzf "$$tmp/tg.tar.gz" -C "$$tmp"; \
	TG_BIN="$$(find "$$tmp" -type f -name tgrep -print -quit)"; \
	test -n "$$TG_BIN" || { echo "tgrep binary not found in archive" >&2; exit 1; }; \
	install -m 0755 "$$TG_BIN" "$$BIN_DIR/tgrep"; \
	echo "tgrep $$LATEST_VERSION installed successfully to $$BIN_DIR/tgrep"

install-console-greps: install-console-ast-grep install-console-ripgrep install-console-tgrep
	@echo "✅ all greps installed (ast-grep, ripgrep, tgrep) → $$(cd "$$(dirname "$$(realpath "$(lastword $(MAKEFILE_LIST))")")" && pwd)/bin"


swiss-upgrade: install-rtk
