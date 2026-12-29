CERT_DIR  := certs
CERT_PFX  := $(CERT_DIR)/selkies-client.pfx
CERT_PASS ?= selkies
OSSL_DIR  := tools
OSSL_BIN  := $(OSSL_DIR)/pkg/usr/bin/osslsigncode

SIDECAR_LINUX := sidecar/bin/linux-amd64/tailscale-sidecar
SIDECAR_WIN   := sidecar/bin/windows-amd64/tailscale-sidecar.exe
SIDECAR_SRC   := $(wildcard sidecar/*.go) sidecar/go.mod sidecar/go.sum

.PHONY: help install start build build-linux build-win sidecar sidecar-test cert clean distclean

help:
	@echo "make install      installe les dépendances npm"
	@echo "make start        lance l'app en mode dev"
	@echo "make sidecar      compile le sidecar Tailscale (Go) pour linux et windows (amd64)"
	@echo "make build        sidecar + AppImage Linux + Windows installeur et portable (signés)"
	@echo "make build-linux  AppImage seulement"
	@echo "make build-win    Windows seulement : installeur et portable (signés avec $(CERT_PFX))"
	@echo "make cert         (re)génère le certificat auto-signé"
	@echo "make clean        supprime dist/"
	@echo "make distclean    supprime dist/, node_modules/, certs/ et le sidecar compilé"

install:
	npm install

node_modules: package.json
	npm install
	@touch node_modules

start: node_modules
	npm start

build: build-linux build-win

build-linux: node_modules $(SIDECAR_LINUX)
	npm run dist:linux

build-win: node_modules $(CERT_PFX) $(OSSL_BIN) $(SIDECAR_WIN)
	ELECTRON_BUILDER_OSSL_SIGNCODE_PATH=$(abspath $(OSSL_BIN)) WIN_CSC_LINK=$(abspath $(CERT_PFX)) WIN_CSC_KEY_PASSWORD=$(CERT_PASS) npm run dist:win

# Tailscale sidecar (sidecar/): static binaries, no cgo. `make start` runs the dev copy of the host platform.
sidecar: $(SIDECAR_LINUX) $(SIDECAR_WIN)

$(SIDECAR_LINUX): $(SIDECAR_SRC)
	cd sidecar && GOOS=linux GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o ../$@ .

$(SIDECAR_WIN): $(SIDECAR_SRC)
	cd sidecar && GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o ../$@ .

sidecar-test:
	cd sidecar && go test ./...

OSSL_VER  := 2.14
OSSL_SRC  := $(OSSL_DIR)/src/osslsigncode-$(OSSL_VER)

# osslsigncode: use apt if available (Debian/Ubuntu), else build from source
# (no root needed either way, e.g. Arch where it is only in the AUR)
$(OSSL_BIN):
ifneq ($(shell command -v apt-get),)
	@mkdir -p $(OSSL_DIR)/dl
	cd $(OSSL_DIR)/dl && apt-get download osslsigncode
	dpkg-deb -x $(OSSL_DIR)/dl/osslsigncode_*.deb $(OSSL_DIR)/pkg
else
	@mkdir -p $(OSSL_SRC) $(dir $(OSSL_BIN))
	curl -fsSL https://github.com/mtrojnar/osslsigncode/archive/refs/tags/$(OSSL_VER).tar.gz \
	  | tar -xz -C $(OSSL_SRC) --strip-components=1
	cmake -S $(OSSL_SRC) -B $(OSSL_SRC)/build -DCMAKE_BUILD_TYPE=Release
	cmake --build $(OSSL_SRC)/build -j
	install -Dm755 $(OSSL_SRC)/build/osslsigncode $(OSSL_BIN)
endif

$(CERT_PFX):
	@mkdir -p $(CERT_DIR)
	openssl req -x509 -newkey rsa:3072 -sha256 -days 1095 -nodes \
	  -keyout $(CERT_DIR)/key.pem -out $(CERT_DIR)/cert.pem \
	  -subj "/CN=Selkies Client" \
	  -addext "keyUsage=digitalSignature" \
	  -addext "extendedKeyUsage=codeSigning"
	openssl pkcs12 -export -inkey $(CERT_DIR)/key.pem -in $(CERT_DIR)/cert.pem \
	  -out $(CERT_PFX) -passout pass:$(CERT_PASS)

cert:
	rm -rf $(CERT_DIR)
	$(MAKE) $(CERT_PFX)

clean:
	rm -rf dist

distclean: clean
	rm -rf node_modules $(CERT_DIR) $(OSSL_DIR) sidecar/bin
