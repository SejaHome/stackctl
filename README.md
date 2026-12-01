# stackctl

Interface pequena para Docker Compose. Requer Linux, Bash e Docker Compose. Para instalar ou atualizar, requer também `curl` e `flock`. Não substitui GNU Make.

## Instalação

Substitua `OWNER/REPO` pelo endereço deste repositório público no GitHub. Em um diretório temporário, baixe e revise o script antes de executá-lo. Não use `sudo`.

```sh
repo=OWNER/REPO
curl -qfsS --proto '=https' -o stackctl "https://raw.githubusercontent.com/$repo/main/bin/stackctl"
# Revise stackctl antes de executar.
bash ./stackctl install "$repo"
```

Adicione `$HOME/.local/bin` ao `PATH` se o diretório ainda não estiver nele. O script não altera arquivos de configuração do shell; faça isso manualmente no seu perfil (por exemplo, `export PATH="$HOME/.local/bin:$PATH"` em `~/.bashrc` ou `~/.zshrc`, conforme o shell usado). Para conferir em um shell novo e em automação:

```sh
command -v stackctl
env -i HOME="$HOME" PATH="$HOME/.local/bin:/usr/bin:/bin" stackctl --version
```

## Configuração do catálogo

A instalação registra o diretório do catálogo local em `${XDG_CONFIG_HOME:-$HOME/.config}/stackctl/config`. O catálogo é o arquivo `stacks.yaml` desse diretório; a instalação nunca cria nem altera esse arquivo. Em um terminal, a instalação mostra o caminho completo padrão (`.../stackctl/stacks.yaml`) e pergunta o diretório: Enter aceita o padrão, e uma alternativa precisa ser um caminho absoluto. Sem terminal, a instalação não pergunta.

Em automação, informe o diretório absoluto pela opção ou pela variável de ambiente; sem escolha, o padrão é registrado sem perguntas:

```sh
bash ./stackctl install --catalog-dir /caminho/absoluto/do/catalogo "$repo"
STACKCTL_CATALOG_DIR=/caminho/absoluto/do/catalogo bash ./stackctl install "$repo"
```

A precedência é opção, depois `STACKCTL_CATALOG_DIR`, depois o arquivo `config`. O `config` contém uma linha `catalog_dir=...` e só é criado se ainda não existir: reinstalações e `stackctl update` preservam a configuração, e uma instalação repetida recusa um diretório diferente do já configurado em vez de sobrescrevê-lo. Para mudar a escolha, edite ou remova o arquivo manualmente. O modo Compose local e `-f` continuam funcionando sem catálogo configurado, e a ferramenta não procura catálogo a partir do diretório corrente.

## Uso

```sh
stackctl status
stackctl up web
stackctl stop web
stackctl logs web
stackctl -f /caminho/compose.yaml restart web
stackctl update
```

Sem `-f`, a ferramenta usa o primeiro diretório ascendente com um arquivo Compose convencional, sem ultrapassar a raiz Git; se houver mais de um candidato naquele diretório, exige indicação explícita. Usa apenas o manifesto escolhido, sem carregar overrides automaticamente. As operações aceitam nomes de serviços, não opções arbitrárias de Compose. `down` remove os containers e redes aplicáveis, sem pedir remoção de volumes. Especifique serviços sempre que não quiser operar o stack completo.

`stackctl update` funciona fora de um projeto. Consulta a `main` pública, baixa o executável do commit exato, valida o formato e a sintaxe e faz a troca somente se o candidato estiver pronto. Não atualiza aplicações nem reinicia containers, e não cria nem reescreve a configuração do catálogo. A origem de confiança é o repositório público escolhido na instalação, por HTTPS; não há verificação de assinatura independente.

Distribuído como está, sem suporte ou contribuições. O código publicado na `main` é a fonte da instalação.
