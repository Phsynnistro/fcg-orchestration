// =============================================================================
//  MongoDB do catalog-api — script de inicialização (roda UMA vez, com o volume vazio).
//
//  A imagem oficial executa todo *.js de /docker-entrypoint-initdb.d como o usuário ROOT.
//  Aqui criamos um usuário de APLICAÇÃO com o mínimo necessário (readWrite só no banco do serviço):
//  a API nunca usa a credencial root (princípio do menor privilégio).
//
//  Os valores vêm de variáveis de ambiente (compose: environment; Kubernetes: Secret).
//  Mesmo conteúdo do ConfigMap catalog-mongo-init em fcg-catalog-api/k8s/07-mongodb.yaml.
// =============================================================================
const database = process.env.MONGO_APP_DATABASE;
const username = process.env.MONGO_APP_USERNAME;
const password = process.env.MONGO_APP_PASSWORD;

db.getSiblingDB(database).createUser({
  user: username,
  pwd: password,
  roles: [{ role: "readWrite", db: database }],
});

print(`Usuário de aplicação '${username}' criado com readWrite em '${database}'.`);
