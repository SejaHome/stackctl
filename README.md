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

Adicione `$HOME/.local/bin` ao `PATH` se o diretório ainda não estiver nele. O script não altera arquivos de configuração do shell.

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

`stackctl update` funciona fora de um projeto. Consulta a `main` pública, baixa o executável do commit exato, valida o formato e a sintaxe e faz a troca somente se o candidato estiver pronto. Não atualiza aplicações nem reinicia containers. A origem de confiança é o repositório público escolhido na instalação, por HTTPS; não há verificação de assinatura independente.

Distribuído como está, sem suporte ou contribuições. O código publicado na `main` é a fonte da instalação.
