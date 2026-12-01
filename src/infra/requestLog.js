// Guarda em memória as últimas requisições atendidas por esta instância da API.
// Usado pela página "Infraestrutura" do front-end para mostrar o log do container ao vivo.
const MAX = 100;
const entries = [];
let seq = 0;

// Rotas de monitoramento não entram no log (o front consulta a cada poucos segundos)
const IGNORE = [/\/health$/, /\/infra\/logs$/];

function requestLogger(req, res, next) {
    const start = process.hrtime.bigint();
    res.on('finish', () => {
        const path = req.originalUrl.split('?')[0];
        if (req.method === 'OPTIONS' || IGNORE.some((re) => re.test(path))) return;
        entries.push({
            id: ++seq,
            time: new Date().toISOString(),
            method: req.method,
            path,
            status: res.statusCode,
            ms: Number((process.hrtime.bigint() - start) / 1000000n),
            error: res.locals.errorMessage,
        });
        if (entries.length > MAX) entries.shift();
    });
    next();
}

function recentLogs() {
    return entries.slice().reverse();
}

module.exports = { requestLogger, recentLogs };
