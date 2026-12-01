const express = require('express');
require('./src/models/associations');
const ExpenseRoutes = require('./src/routes/expenses');
const AuthRoutes = require('./src/routes/auth');
const CategoryRoutes = require('./src/routes/category');
const DashboardRoutes = require('./src/routes/dashboard');
const app = express()
const cors = require('cors');
const os = require('os');
const { requestLogger, recentLogs } = require('./src/infra/requestLog');
const authMiddleware = require('./src/middlewares/auth');
const baseUrl = '/api/v2'

app.use(cors());
app.use(requestLogger);
app.use(express.json());
app.use(express.urlencoded({ extended: true }));

// Dados do processo/container, exibidos na página "Infraestrutura" do front-end.
// Dentro do Docker, o hostname é o ID curto do container.
const instance = () => ({
    container: os.hostname(),
    node: process.version,
    uptimeSeconds: Math.round(process.uptime()),
});

// Health check: comprova a comunicação API (container) -> MySQL (container)
app.get(`${baseUrl}/health`, async (req, res) => {
    const { sequelize } = require('./src/database/db');
    const start = Date.now();
    try {
        const [[row]] = await sequelize.query('SELECT VERSION() AS version, NOW() AS now');
        res.json({ api: 'ok', database: 'ok', dbHost: process.env.MYSQL_HOST, mysqlVersion: row.version, dbTime: row.now, dbLatencyMs: Date.now() - start, ...instance() });
    } catch (e) {
        res.status(503).json({ api: 'ok', database: 'erro', dbHost: process.env.MYSQL_HOST, error: e.message, ...instance() });
    }
});

// Últimas requisições atendidas por este container (só para usuários logados)
app.get(`${baseUrl}/infra/logs`, authMiddleware, (req, res) => {
    res.json({ container: os.hostname(), logs: recentLogs() });
});

app.use(`${baseUrl}/`, AuthRoutes);
app.use(`${baseUrl}/categories`, CategoryRoutes);
app.use(`${baseUrl}/expenses`, ExpenseRoutes);
app.use(`${baseUrl}/dashboard`, DashboardRoutes);
app.use((err, req, res, next) => {
    const status = err.statusCode || 500;
    res.locals.errorMessage = err.message;
    console.log(err);
    res.status(status).json({ error: err.message });
});



async function main() {
    try {
        app.listen(3000, () => {
            console.info("Servidor Rodando na porta 3000");
        })
    } catch (error) {
        console.log(error)
    }
}

main();


