.PHONY: setup run lint test install-hooks release

setup:
	bundle config set --local path vendor/bundle
	bundle install
	npm ci

run:
	bundle exec ruby app.rb -o 127.0.0.1 -p 4567

lint:
	bundle exec ruby -c app.rb
	bundle exec ruby -c forum.rb
	for view in views/*.erb; do (echo "def render"; erb -x "$$view"; echo end) | ruby -c || exit 1; done

test:
	node --test test/*.cjs

install-hooks:
	git config core.hooksPath .githooks

release: lint test
	git tag -a "$$(date +%Y%m%d)" -m "htmxBulletin $$(date +%Y%m%d)"
