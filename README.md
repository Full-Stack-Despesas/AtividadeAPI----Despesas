#  README do Projeto
#  Alunos - Lorenzo Bruno Bueno
#  Curso - Análise e Desenvolvimento de Sistemas
#  Link do Projeto no Github: https://github.com/Full-Stack-Despesas/AtividadeAPI----Despesas.git

> **Projeto DevOps, Equipe 3: Containers e Arquitetura Serverless.** A mesma aplicação roda em dois modelos:
> esta API em **containers** (Docker Compose, Parte A) e a operação de categorias em uma **função serverless**
> (Azure Functions, Parte B).
>
> | Repositório | Papel |
> | --- | --- |
> | **AtividadeAPI----Despesas** (este) | Back-end Express + Dockerfile + Docker Compose |
> | [FrontendDespesas](https://github.com/Full-Stack-Despesas/FrontendDespesas) | Front-end React/Vite |
> | [FunctionDespesas](https://github.com/LorenzoBrunoBueno/FunctionsDespesas) | Azure Function `categorias` (GET/POST) |
>
> ```
> Front-end ──► API Express (container "api") ──rede despesas-net──► MySQL (container "db")
>     │                                         └─(modo TiDB)──────► TiDB Cloud Serverless
>     └──► Azure Function "categorias" (mesmo JWT) ─────────────────► TiDB Cloud Serverless
> ```

# Descrição do Projeto

## OBJETIVO DA API
 - Desenvolver Endpoints funcionais para visualização, cadastro, alteração, remoção e outras operações para um sistema de registro para despesas, categorias e usuários, além de endpoints para dashboard, armazenando esses dados em um banco de dados MySQL (local, em container ou no TiDB Cloud).

## FERRAMENTAS UTILIZADAS
 - NPM
 - Node.js
 - Postman
 - Express.js
 - bcrypt
 - jwt
 - sequelize
 - Visual Studio Code

## EXECUTANDO:
 - clone o repositório do github utilizando: git clone https://github.com/Full-Stack-Despesas/AtividadeAPI----Despesas.git
 - dentro da pasta AtividadeAPI----Despesas, rode o comando: npm install.
 - depois entre na pasta "database" dentro da pasta "src" do projeto e rode o comando para executar as migrations: npx sequelize-cli db:migrate
 - na mesma pasta, rode o comando para executar os seeders: npx sequelize-cli db:seed:all
 - volte para a raiz do projeto e rode o comando: npm start
 - pronto, o servidor já está rodando.

## EXECUTANDO COM DOCKER (Parte A - Containers)
 - Arquivos: `Dockerfile` (imagem da API), `docker-entrypoint.sh` (roda migrations + seeders ao subir) e `docker-compose.yml`.
 - Serviços do compose:
   - `db`: MySQL 8.4 (porta 3307 no host, para não conflitar com um MySQL local), dados persistidos no volume `db_data`.
   - `api`: esta API Node, porta 3000. Só sobe depois que o healthcheck do `db` passa.
   - `web`: o front-end React, construído a partir do repositório irmão `../FrontendDespesas` (Dockerfile multi-stage: Node compila com Vite, nginx serve os arquivos estáticos), porta 5173. As URLs da API e da Azure Function entram como *build args* (`VITE_FUNCTION_URL` pode ser sobrescrita por variável de ambiente).
 - Os containers ficam na rede `despesas-net`; a API acessa o banco pelo hostname `db` (DNS interno do Docker), e não por `localhost`.
 - Os dois repositórios precisam estar lado a lado (`AtividadeAPI----Despesas/` e `FrontendDespesas/`).

```bash
docker compose up -d --build        # sobe banco + API + front
docker compose ps                   # db "healthy", api e web "running"
docker compose logs -f api          # migrations, seeders e "Servidor Rodando na porta 3000"
```

### Script de demonstração (`demo.sh`)
O script só encadeia comandos do Docker, `curl` e Azure CLI que também podem ser rodados à mão.
Ele não muda nada na aplicação: serve para a demonstração ter menos passos e menos chance de erro.

```bash
./demo.sh local     # front + API + MySQL, tudo em containers; espera a API responder
./demo.sh tidb      # recria só a API apontando para o TiDB (precisa de ~/azure-despesas.env)
./demo.sh status    # containers, health da API, front e teste da Azure Function
TOKEN=$(./demo.sh token)   # JWT para testar a API e a Function pelo terminal
./demo.sh metricas  # execuções da Azure Function por minuto (Ctrl+C para sair)
./demo.sh down      # para e remove os containers (mantém o volume do MySQL)
```

#### O que cada comando executa

**`./demo.sh local`**: modo totalmente local (front, API e MySQL em containers).
```bash
ss -ltnp | grep ':5173 '              # 1. aborta se a porta 5173 estiver ocupada (ex.: um "npm run dev" esquecido)
docker compose up -d --build          # 2. build das imagens e sobe db, api e web
curl -sf localhost:3000/api/v2/health # 3. repete a cada 2 s, por até 2 min, até a API responder
docker compose ps                     # 4. mostra os containers
```
Se a API estava no modo TiDB, o passo 2 recria o container `api` com a configuração original (`MYSQL_HOST=db`).

**`./demo.sh tidb`**: API no TiDB Cloud, o mesmo banco da Azure Function. Liga a contingência de categorias no front.
```bash
source ~/azure-despesas.env           # 1. carrega TIDB_HOST, TIDB_PORT, TIDB_USER e TIDB_PASS (fora do Git)
docker compose -f docker-compose.yml -f docker-compose.tidb.yml up -d --build api   # 2. recria só a API
curl -sf localhost:3000/api/v2/health # 3. espera a API responder (o health mostra "dbHost": ...tidbcloud.com)
```
O arquivo `docker-compose.tidb.yml` é um *override*: troca as variáveis `MYSQL_*` da API pelas do TiDB, liga
`MYSQL_SSL=true` e remove o `depends_on` do `db`. Os containers `db` e `web` não são tocados.

**`./demo.sh status`**: diagnóstico rápido, sem alterar nada.
```bash
docker compose ps                                          # estado dos containers
curl -s localhost:3000/api/v2/health                       # API e banco
curl -s -o /dev/null -w "%{http_code}" localhost:5173      # front-end
TOKEN=$(./demo.sh token)                                   # login para obter o JWT
curl -H "Authorization: Bearer $TOKEN" https://func-despesas-25558.azurewebsites.net/api/categorias   # Function
```

**`./demo.sh token`**: login com o usuário do seeder e impressão do JWT.
```bash
curl -s -X POST localhost:3000/api/v2/auth/login -H 'Content-Type: application/json' \
  -d '{"email":"lorenzo@email.com","password":"123456"}'  # o script extrai data.token da resposta
```
Outro usuário: `LOGIN_EMAIL=... LOGIN_PASS=... ./demo.sh token`.

**`./demo.sh metricas`**: execuções da Function lidas das métricas da plataforma Azure (funciona sem Application
Insights; o `func azure functionapp logstream` não é suportado no plano Flex Consumption).
```bash
source ~/azure-despesas.env                                       # RG (grupo de recursos)
ID=$(az functionapp show -g $RG -n func-despesas-25558 --query id -o tsv)
az monitor metrics list --resource $ID \
  --metric OnDemandFunctionExecutionCount OnDemandFunctionExecutionUnits \
  --interval PT1M --aggregation Total --offset 20m                # repetido a cada 15 s
```
A tabela mostra, por minuto, o número de execuções e o consumo em GB-s, a unidade de cobrança da Azure
(a métrica vem em MB·ms: GB-s = valor / 1024 / 1000). Os dados chegam com 1 a 3 min de atraso.
Requer `az login`.

**`./demo.sh down`**: para tudo.
```bash
docker compose down      # remove os containers e a rede; o volume db_data (dados do MySQL) é mantido
```

### Demonstrando a comunicação entre os containers
```bash
curl http://localhost:3000/api/v2/health
# {"api":"ok","database":"ok","dbHost":"db","mysqlVersion":"8.4.x",...}

docker compose exec api getent hosts db                          # nome "db" resolve para o IP do container MySQL
docker compose exec db mysql -uapp -papp123 expenses -e "select name from category;"
```

### Testando a aplicação em execução
```bash
# login com usuário do seeder (senha 123456)
curl -X POST http://localhost:3000/api/v2/auth/login -H 'Content-Type: application/json' \
  -d '{"email":"lorenzo@email.com","password":"123456"}'
```
 - Depois rode o front-end (`FrontendDespesas`: `npm run dev`) e faça login com `lorenzo@email.com` / `123456`.
 - Para parar: `docker compose down` (adicione `-v` para apagar também os dados do banco).

### Comandos de operação dos containers
```bash
docker compose up -d --build      # cria/atualiza e inicia
docker compose ps                 # estado (healthy/running)
docker compose logs -f api        # logs da API
docker compose stop db            # interrompe um serviço (experimento de falha)
docker compose start db           # recupera o serviço
docker compose down               # remove containers e rede (dados ficam no volume db_data)
```

### Experimento: interromper um container
```bash
docker compose stop db
curl -s -w "\nHTTP %{http_code}\n" http://localhost:3000/api/v2/health
# HTTP 503 {"api":"ok","database":"erro",...}: a API continua de pé, mas sem o banco não atende
docker compose start db           # aguarde o "healthy" em docker compose ps
curl -s http://localhost:3000/api/v2/health      # volta "database":"ok"
```
Com `docker compose stop api`, o front-end perde login, despesas e dashboard, mas a página **Categorias**
continua funcionando, porque usa a função serverless, que é independente do container.

## EXECUTANDO COM O BANCO NA NUVEM (TiDB): demo integrada com a Azure Function
A Azure Function grava no **TiDB Cloud Serverless** (MySQL compatível). Para que a API e a função usem os
**mesmos dados**, o override `docker-compose.tidb.yml` aponta o container `api` para o TiDB, em vez do container `db`:

```bash
# variáveis TIDB_HOST, TIDB_PORT, TIDB_USER, TIDB_PASS definidas no shell (nunca no repositório)
docker compose -f docker-compose.yml -f docker-compose.tidb.yml up -d --build api
curl -s http://localhost:3000/api/v2/health       # "dbHost": "...tidbcloud.com"

docker compose up -d --build                      # volta para o MySQL do container
```
- TLS é ativado com `MYSQL_SSL=true` (usado por `src/database/db.js` e pelas migrations).
- As migrations/seeders rodam no entrypoint e são idempotentes (`SequelizeMeta` / `SequelizeData`).

 ## TESTANDO
 - Depois efetuar a etapa acima, o servidor estará rodando na porta 3000, em http://localhost:3000.
 - O body das requisições já está pré-montado nas rotas dentro da collection do Postman, presente na pasta Postman.
 - Para utilizar as rotas, apenas importe o arquivo para o seu Postman.
 - Não escrevi nenhum script para colocar automaticamente o token de autenticação nas rotas.
 - Caso precise, insira a sua chave token como tipo "Bearer token" dentro da aba "Authorization" da requisição Postman


 ## VARIÁVEIS DE AMBIENTE
 | Variável | Padrão | Descrição |
 | --- | --- | --- |
 | `MYSQL_HOST` / `MYSQL_PORT` | `127.0.0.1` / `3306` | No compose: `db` / `3306`. TiDB: porta `4000` |
 | `MYSQL_DATABASE` / `MYSQL_USER` / `MYSQL_PASSWORD` | `expenses` / `root` / vazio | Credenciais do banco |
 | `MYSQL_SSL` | vazio | `true` para bancos na nuvem (TLS) |
 | `JWT_SECRET` / `JWT_EXPIRES_IN` | `dev-secret` (no compose: `segredo`) / `1d` | Mesmo `JWT_SECRET` da Azure Function |

 Valores reais ficam no `.env` (ignorado pelo Git) ou nas variáveis do shell. Nenhuma senha vai para o repositório.

 ## USO DE FERRAMENTAS DE IA
 - **Claude Code (Anthropic):** apoio na criação do `Dockerfile`, `docker-compose.yml`, `docker-entrypoint.sh` e
   do endpoint `/health`; implementação e testes automatizados da Azure Function; diagnóstico dos impedimentos
   na Azure (elegibilidade, política de regiões, falta de MySQL) e escolha do TiDB; deploy; documentação e
   roteiro da apresentação. Todo o código foi revisado e testado pela equipe.
 - *(Equipe: completar com outras ferramentas usadas e como contribuíram.)*

 ## ROTAS DA API - !!!DEPRECATED!!!

 - Verifique as rotas importando a collection do Postman!!!

    + -------------------------------------------------------------------------------------------------- +
    |  Método  |            Rota            |                         Descrição                          |
    | ________ | __________________________ | __________________________________________________________ |
    | - GET    | /expenses                  | Pegar todas as despesas.                                   |
    | - GET    | /expenses/:id              | Pegar uma despesa em específico, pelo ID.                  |
    | - GET    | /expenses/summary/total    | Pegar o valor somado total das despesas.                   |
    | - GET    | /expenses/summary/category | Pegar o valor somado total das despesas de cada categoria. |
    | - POST   | /expenses                  | Cadastrar uma despesa.                                     |
    | - PUT    | /expenses/:id              | Alterar as Informações de uma despesa pelo ID.             |
    | - DELETE | /expenses/:id              | Deletar uma despesa em específico pelo ID.                 |
    + -------------------------------------------------------------------------------------------------- +

## MODELO DE DADOS - !!!DEPRECATED!!!

- A nova modalem de dados está dentro da pasta "database" no arquivo "DATABASE_TABELAS.sql"

### Entidade Expense/Despesa - !!!DEPRECATED!!!

    + ----------------------------------------------------------------- +
    |                             Expense                               |
    | _________________________________________________________________ |
    |    Nome     |                        Atributos                    |
    | ___________ | ___________________________________________________ |
    | id          | Primary Key, Auto_Increment, NOT NULL, INT UNSIGNED |
    | title       | String, NOT NULL                                    |
    | amount      | Float, UNSIGNED, NOT NULL                           | 
    | category    | String                                              |
    | date        | Date, NOT NULL, > Date.now()                        |
    | description | String                                              |
    | createdAt   | Datetime NOT NULL                                   |  
    + ----------------------------------------------------------------- +
