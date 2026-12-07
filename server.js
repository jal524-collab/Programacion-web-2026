const express = require('express');
const bcrypt = require('bcrypt');
const path = require('path');
const pool = require('./db');
require('dotenv').config();

const app = express();
const PORT = process.env.PORT || 3000;
const AES_KEY = process.env.AES_KEY || 'CLAVE_SUPER_SECRETA_ENV';

app.use(express.json({ limit: '3mb' }));
app.use(express.static(path.join(__dirname)));

app.post('/api/registro', async (req, res) => {
    try {
        const usuario = (req.body.usuario || '').trim();
        const correo = (req.body.correo || '').trim().toLowerCase();
        const contrasena = req.body.contrasena || '';
        const foto = req.body.foto || './imagenes/logo.png';
        const codigoRespaldo = (req.body.codigoRespaldo || '').trim() || null;

        const regexGmail = /^[a-zA-Z0-9._%+-]+@gmail\.com$/;

        if (!usuario || usuario.length > 40) {
            return res.status(400).json({ ok: false, error: 'Nombre de usuario inválido (máx. 40 caracteres).' });
        }
        if (!regexGmail.test(correo)) {
            return res.status(400).json({ ok: false, error: 'El correo debe ser una dirección válida de @gmail.com.' });
        }
        if (contrasena.length < 8 || contrasena.length > 72) {
            return res.status(400).json({ ok: false, error: 'La contraseña debe tener entre 8 y 72 caracteres.' });
        }

        const passwordHash = await bcrypt.hash(contrasena, 10);

        const [result] = await pool.execute(
            `INSERT INTO usuarios (nombre_usuario, correo, password_hash, codigo_respaldo_enc, avatar_url)
             VALUES (?, ?, ?, IF(? IS NULL, NULL, AES_ENCRYPT(?, ?)), ?)`,
            [usuario, correo, passwordHash, codigoRespaldo, codigoRespaldo, AES_KEY, foto]
        );

        return res.status(201).json({
            ok: true,
            id_usuario: result.insertId,
            usuario,
            correo,
            foto
        });
    } catch (err) {
        if (err.code === 'ER_DUP_ENTRY') {
            return res.status(409).json({ ok: false, error: 'Ese nombre de usuario o correo ya está registrado.' });
        }
        console.error('Error en /api/registro:', err);
        return res.status(500).json({ ok: false, error: 'Error interno al registrar el perfil.' });
    }
});

app.get('/api/cartas', async (req, res) => {
    try {
        const buscar = (req.query.q || '').trim();
        if (buscar) {
            const [rows] = await pool.execute(
                `SELECT id_carta, nombre, tipo, nivel, detalles, atk, def, descripcion, imagen_url
                 FROM cartas
                 WHERE LOWER(nombre) LIKE LOWER(?)
                 ORDER BY id_carta ASC`,
                [`%${buscar}%`]
            );
            return res.json(rows);
        }

        const [rows] = await pool.execute(
            `SELECT id_carta, nombre, tipo, nivel, detalles, atk, def, descripcion, imagen_url
             FROM cartas
             ORDER BY id_carta ASC`
        );
        return res.json(rows);
    } catch (err) {
        console.error('Error en /api/cartas:', err);
        return res.status(500).json({ ok: false, error: 'Error al consultar cartas.' });
    }
});

app.post('/api/deck/agregar', async (req, res) => {
    try {
        const idUsuario = Number(req.body.id_usuario);
        const idCarta = Number(req.body.id_carta);

        if (!idUsuario || !idCarta) {
            return res.status(400).json({ ok: false, error: 'id_usuario e id_carta son obligatorios.' });
        }

        await pool.execute('CALL sp_agregar_carta_deck(?, ?, @resultado)', [idUsuario, idCarta]);
        const [outRows] = await pool.execute('SELECT @resultado AS resultado');
        const mensaje = outRows[0]?.resultado || '';

        if (mensaje.startsWith('ERROR:')) {
            return res.status(400).json({ ok: false, error: mensaje });
        }

        return res.json({ ok: true, mensaje });
    } catch (err) {
        console.error('Error en /api/deck/agregar:', err);
        return res.status(500).json({ ok: false, error: 'Error al agregar carta al deck.' });
    }
});

app.get('/api/deck/:idUsuario', async (req, res) => {
    try {
        const idUsuario = Number(req.params.idUsuario);
        if (!idUsuario) {
            return res.status(400).json({ ok: false, error: 'idUsuario inválido.' });
        }

        const [resumenRows] = await pool.execute(
            'SELECT * FROM vista_resumen_decks WHERE id_usuario = ?',
            [idUsuario]
        );

        const [cartasRows] = await pool.execute(
            `SELECT c.id_carta, c.nombre, c.tipo, c.nivel, c.detalles, c.atk, c.def, c.descripcion, c.imagen_url, dc.copias
             FROM decks d
             JOIN deck_cartas dc ON dc.id_deck = d.id_deck
             JOIN cartas c ON c.id_carta = dc.id_carta
             WHERE d.id_usuario = ?
             ORDER BY c.id_carta ASC`,
            [idUsuario]
        );

        return res.json({
            resumen: resumenRows[0] || null,
            cartas: cartasRows
        });
    } catch (err) {
        console.error('Error en /api/deck/:idUsuario:', err);
        return res.status(500).json({ ok: false, error: 'Error al obtener el deck.' });
    }
});

app.post('/api/deck/quitar', async (req, res) => {
    try {
        const idUsuario = Number(req.body.id_usuario);
        const idCarta = Number(req.body.id_carta);

        const [decks] = await pool.execute('SELECT id_deck FROM decks WHERE id_usuario = ?', [idUsuario]);
        if (!decks.length) {
            return res.status(404).json({ ok: false, error: 'Deck no encontrado.' });
        }

        const idDeck = decks[0].id_deck;
        const [actuales] = await pool.execute(
            'SELECT copias FROM deck_cartas WHERE id_deck = ? AND id_carta = ?',
            [idDeck, idCarta]
        );

        if (!actuales.length) {
            return res.status(404).json({ ok: false, error: 'La carta no está en el deck.' });
        }

        if (actuales[0].copias > 1) {
            await pool.execute(
                'UPDATE deck_cartas SET copias = copias - 1 WHERE id_deck = ? AND id_carta = ?',
                [idDeck, idCarta]
            );
        } else {
            await pool.execute(
                'DELETE FROM deck_cartas WHERE id_deck = ? AND id_carta = ?',
                [idDeck, idCarta]
            );
        }

        return res.json({ ok: true, mensaje: 'Copia eliminada del deck.' });
    } catch (err) {
        console.error('Error en /api/deck/quitar:', err);
        return res.status(500).json({ ok: false, error: 'Error al quitar carta del deck.' });
    }
});

app.get('/api/salas', async (req, res) => {
    try {
        const [rows] = await pool.execute(
            `SELECT s.id_sala, u.nombre_usuario AS anfitrion, u.avatar_url, s.ocupados, s.capacidad, s.estado
             FROM salas_duelo s
             JOIN usuarios u ON u.id_usuario = s.id_anfitrion
             ORDER BY s.id_sala ASC`
        );
        return res.json(rows);
    } catch (err) {
        console.error('Error en /api/salas:', err);
        return res.status(500).json({ ok: false, error: 'Error al consultar salas.' });
    }
});

app.post('/api/salas/:id/unirse', async (req, res) => {
    try {
        const idSala = Number(req.params.id);
        if (!idSala) {
            return res.status(400).json({ ok: false, error: 'ID de sala inválido.' });
        }

        await pool.execute('CALL sp_unirse_a_sala(?, @mensaje)', [idSala]);
        const [rows] = await pool.execute('SELECT @mensaje AS mensaje');
        const mensaje = rows[0]?.mensaje || '';

        if (mensaje.startsWith('ERROR:')) {
            return res.status(400).json({ ok: false, error: mensaje });
        }

        return res.json({ ok: true, mensaje });
    } catch (err) {
        console.error('Error en /api/salas/:id/unirse:', err);
        return res.status(500).json({ ok: false, error: 'Error al unirse a la sala.' });
    }
});

app.listen(PORT, () => {
    console.log(`Servidor corriendo en http://localhost:${PORT}`);
});