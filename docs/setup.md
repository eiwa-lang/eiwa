# Getting Started (Setup & Dependencies)

Para desenvolver ou compilar o motor da linguagem **Eiwa**, você precisará preparar o seu ambiente de desenvolvimento com algumas ferramentas primordiais. Por ser construído em **Zig** e compilar via **LLVM**, o Eiwa exige uma *toolchain* de sistemas instalada.

## 1. Dependências do Sistema

### Zig (Compilador Principal)
O código fonte do Eiwa é escrito em Zig. Você precisa do compilador do Zig para "compilar o nosso compilador".
- **Versão Suportada:** 0.16.0+
- **Instalação Oficial:** [https://ziglang.org/download/](https://ziglang.org/download/)
- Verifique a instalação rodando: `zig version`

### Boehm Garbage Collector (Gestão de Memória)
Como o Eiwa gera código que aloca memória dinamicamente, usamos o Boehm-Demers-Weiser GC para rastrear e limpar a memória (evitando *Memory Leaks* crônicos). Sem isso, o compilador vai falhar acusando a ausência da flag `-lgc`.

### LLVM 21+ (Emissor Nativo & JIT)
O backend nativo do Eiwa é o **LLVM**: compila a AST resolvida para LLVM IR em memória, executa via JIT para loops de desenvolvimento instantâneos e otimiza com `-O3` para binários de produção. O sistema precisa do **LLVM 21+** instalado com os arquivos de cabeçalho (`llvm-c`).

**Instalação das Dependências no Linux (Ubuntu/Debian):**
```bash
sudo apt update
sudo apt install libgc-dev llvm-21-dev
```

**Instalação no macOS:**
```bash
brew install bdw-gc llvm@21
```

Em Macs Intel (o Homebrew não fornece mais bottles x86_64 de LLVM 21), instale via conda-forge/micromamba os pacotes `llvmdev=21.1.8 libllvm21=21.1.8 bdw-gc=8.2.12` em `/usr/local/opt/llvm@21` — o CI de release usa esse prefixo; se instalar em outro lugar, exporte `LLVM_PATH`/`GC_PATH` e aponte `DYLD_LIBRARY_PATH` para `<prefixo>/lib`.

**Instalação no Windows (MSYS2 / vcpkg):**
```bash
# MSYS2 MinGW-w64:
pacman -S mingw-w64-x86_64-gc mingw-w64-x86_64-llvm

# Ou vcpkg:
vcpkg install bdw-gc
```

---

## 2. Compilando o Compilador (`eiwac`) e o CLI (`eiwa`)

Com as dependências instaladas, acesse a raiz do projeto e construa o backend do compilador usando o *build system* nativo do Zig:

```bash
zig build
```
Esse comando compila toda a engine (Lexer, Parser, TypeChecker e o backend LLVM) e instala o binário do compilador em `bin/eiwac`.

Para também gerar o CLI de desenvolvimento `eiwa` (escrito na própria Eiwa), compile-o com o backend recém-construído:

```bash
./bin/eiwac build -o bin/eiwa cli/src/main.ei
```

> **`eiwac` × `eiwa`:** `eiwac` é o backend do compilador (Zig) que compila arquivos `.ei`. `eiwa` é o CLI de desenvolvimento (Eiwa) que gerencia projetos, dependências e delega compilação/execução para o `eiwac`. Para scripts avulsos e a suíte de testes, use o `eiwac` diretamente; para projetos, use o `eiwa`.

---

## 3. Comandos Úteis

### Backend Compilador (`eiwac`)

### `eiwac run <arquivo.ei>`
*Foco: Desenvolvimento Rápido.*
Lê o código Eiwa, compila para LLVM IR em memória e executa imediatamente via JIT — sem arquivos intermediários no disco. O tempo de resposta é quase instantâneo.

### `eiwac build <arquivo.ei>`
*Foco: Geração de Artefato Estático.*
Lê o código, emite LLVM IR, passa pelo pipeline de otimização do LLVM (`-O3`) e gera um binário nativo estático pronto para distribuição.

### CLI de Desenvolvimento (`eiwa`)
Gerencia projetos (`eiwa.yaml`, `src/main.ei`), dependências git e delega `run`/`build`/`test` para o backend. Ver a [Language Tour, Seção 30](language_tour.md#30-developer-cli-eiwa).
