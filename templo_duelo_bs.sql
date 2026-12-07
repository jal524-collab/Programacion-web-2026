-- ============================================================================
-- PROYECTO: Yu-Gi-Oh! Templo de Duelo (Base de Datos Relacional)
-- MOTOR: MySQL 8.x / MariaDB compatible con utf8mb4
-- PROPÓSITO: Almacenar usuarios, catálogo de cartas, decks (máx. 40 cartas y
--            3 copias por carta), salas de duelo y bitácora de auditoría.
-- ============================================================================

-- Crea la base de datos solo si aún no existe y define utf8mb4 para soportar
-- acentos, emojis y caracteres especiales del español y nombres de cartas.
CREATE DATABASE IF NOT EXISTS templo_duelo_db
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;

-- Selecciona la base de datos activa para las siguientes instrucciones.
USE templo_duelo_db;

-- ============================================================================
-- 1. TABLA: usuarios
-- Almacena las cuentas de los duelistas.
-- Seguridad:
--   * password_hash: guarda el hash generado con bcrypt/Argon2 (nunca texto plano).
--   * codigo_respaldo_enc: almacena un dato sensible cifrado con AES_ENCRYPT.
-- ============================================================================
CREATE TABLE IF NOT EXISTS usuarios (
    id_usuario INT AUTO_INCREMENT PRIMARY KEY COMMENT 'Identificador único del duelista',
    nombre_usuario VARCHAR(40) NOT NULL UNIQUE COMMENT 'Alias público del jugador',
    correo VARCHAR(120) NOT NULL UNIQUE COMMENT 'Correo electrónico único para la cuenta',
    password_hash VARCHAR(255) NOT NULL COMMENT 'Hash seguro de contraseña (bcrypt/Argon2)',
    codigo_respaldo_enc VARBINARY(255) NULL COMMENT 'Dato sensible cifrado simétricamente con AES_ENCRYPT',
    avatar_url VARCHAR(255) DEFAULT './imagenes/logo.png' COMMENT 'Ruta o imagen de perfil del usuario',
    rol ENUM('duelista', 'admin') DEFAULT 'duelista' COMMENT 'Rol del usuario dentro del sistema',
    creado_en TIMESTAMP DEFAULT CURRENT_TIMESTAMP COMMENT 'Fecha y hora de registro'
) COMMENT='Tabla de duelistas registrados en Templo de Duelo';

-- ============================================================================
-- 2. TABLA: cartas
-- Catálogo oficial de cartas disponibles para consultar y armar decks.
-- ============================================================================
CREATE TABLE IF NOT EXISTS cartas (
    id_carta INT AUTO_INCREMENT PRIMARY KEY COMMENT 'Identificador único de la carta',
    nombre VARCHAR(100) NOT NULL UNIQUE COMMENT 'Nombre oficial de la carta',
    tipo VARCHAR(30) NOT NULL COMMENT 'Atributo o tipo elemental (Oscuridad, Luz, Viento, etc.)',
    nivel TINYINT UNSIGNED NOT NULL COMMENT 'Nivel o rango de la carta',
    detalles VARCHAR(80) NOT NULL COMMENT 'Subtipo y clasificación (ej. Lanzador de Conjuros/Efecto)',
    atk INT NOT NULL COMMENT 'Puntos de ataque',
    def INT NOT NULL COMMENT 'Puntos de defensa',
    descripcion TEXT NOT NULL COMMENT 'Texto de efecto o lore de la carta',
    imagen_url VARCHAR(255) NOT NULL COMMENT 'Ruta de la imagen de la carta'
) COMMENT='Catálogo de cartas del juego';

-- ============================================================================
-- 3. TABLA: decks
-- Representa el mazo principal de cada usuario (relación 1:1 con usuarios).
-- ============================================================================
CREATE TABLE IF NOT EXISTS decks (
    id_deck INT AUTO_INCREMENT PRIMARY KEY COMMENT 'Identificador único del deck',
    id_usuario INT NOT NULL UNIQUE COMMENT 'Dueño del deck (un deck principal por usuario)',
    nombre_deck VARCHAR(60) DEFAULT 'Deck Principal' COMMENT 'Nombre personalizado del deck',
    actualizado_en TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT 'Última modificación del deck',
    CONSTRAINT fk_deck_usuario FOREIGN KEY (id_usuario)
        REFERENCES usuarios(id_usuario) ON DELETE CASCADE
) COMMENT='Mazos pertenecientes a cada duelista';

-- ============================================================================
-- 4. TABLA: deck_cartas
-- Tabla intermedia (relación N:M entre decks y cartas) que guarda cuántas
-- copias de cada carta tiene el jugador en su deck (entre 1 y 3 copias).
-- ============================================================================
CREATE TABLE IF NOT EXISTS deck_cartas (
    id_deck INT NOT NULL COMMENT 'Referencia al deck',
    id_carta INT NOT NULL COMMENT 'Referencia a la carta agregada',
    copias TINYINT UNSIGNED NOT NULL DEFAULT 1 COMMENT 'Cantidad de copias en el deck (1 a 3)',
    PRIMARY KEY (id_deck, id_carta),
    CONSTRAINT fk_dc_deck FOREIGN KEY (id_deck)
        REFERENCES decks(id_deck) ON DELETE CASCADE,
    CONSTRAINT fk_dc_carta FOREIGN KEY (id_carta)
        REFERENCES cartas(id_carta) ON DELETE RESTRICT,
    CONSTRAINT chk_copias_rango CHECK (copias BETWEEN 1 AND 3)
) COMMENT='Detalle de cartas y número de copias por deck';

-- ============================================================================
-- 5. TABLA: salas_duelo
-- Gestiona las salas disponibles para duelos, su cupo y su estado.
-- ============================================================================
CREATE TABLE IF NOT EXISTS salas_duelo (
    id_sala INT AUTO_INCREMENT PRIMARY KEY COMMENT 'Identificador único de la sala',
    id_anfitrion INT NOT NULL COMMENT 'Usuario que creó o encabeza la sala',
    ocupados TINYINT UNSIGNED NOT NULL DEFAULT 1 COMMENT 'Jugadores actualmente en la sala',
    capacidad TINYINT UNSIGNED NOT NULL DEFAULT 2 COMMENT 'Cupo máximo de jugadores en la sala',
    estado ENUM('abierta', 'llena', 'mantenimiento') DEFAULT 'abierta' COMMENT 'Estado actual de la sala',
    CONSTRAINT fk_sala_anfitrion FOREIGN KEY (id_anfitrion)
        REFERENCES usuarios(id_usuario),
    CONSTRAINT chk_ocupados_cap CHECK (ocupados <= capacidad)
) COMMENT='Salas de duelo y control de cupo';

-- ============================================================================
-- 6. TABLA: bitacora_duelos
-- Tabla de auditoría llenada automáticamente por un TRIGGER cada vez que
-- cambia el estado o la ocupación de una sala de duelo.
-- ============================================================================
CREATE TABLE IF NOT EXISTS bitacora_duelos (
    id_log INT AUTO_INCREMENT PRIMARY KEY COMMENT 'Identificador del registro de auditoría',
    id_sala INT NOT NULL COMMENT 'Sala afectada por el cambio',
    estado_anterior VARCHAR(20) COMMENT 'Estado previo de la sala',
    estado_nuevo VARCHAR(20) COMMENT 'Nuevo estado de la sala',
    ocupados_nuevos TINYINT UNSIGNED COMMENT 'Cantidad de jugadores tras el cambio',
    cambiado_en TIMESTAMP DEFAULT CURRENT_TIMESTAMP COMMENT 'Momento exacto del cambio'
) COMMENT='Bitácora automática de cambios en salas de duelo';

-- ============================================================================
-- A. DATOS INICIALES Y CIFRADO DE DATOS SENSIBLES
-- ============================================================================

-- Inserta un usuario de prueba solo si no existe (INSERT IGNORE evita duplicados).
-- La contraseña ya va en formato hash y codigo_respaldo_enc se cifra con AES_ENCRYPT.
-- Nota: En el backend real, la clave AES debe leerse desde variables de entorno (.env).
INSERT IGNORE INTO usuarios (nombre_usuario, correo, password_hash, codigo_respaldo_enc, avatar_url)
VALUES (
    'YugiMoto_99',
    'yugi@gmail.com',
    '$2b$10$EjemploHashBcryptValidoDe60CaracteresMinimoParaPruebas12345',
    AES_ENCRYPT('DUEL-COD-7788', 'CLAVE_SUPER_SECRETA_ENV'),
    './imagenes/logo.png'
);

-- Carga el catálogo inicial de cartas del sitio.
INSERT IGNORE INTO cartas (nombre, tipo, nivel, detalles, atk, def, descripcion, imagen_url) VALUES
('Kuriboh', 'Oscuridad', 1, 'Demonio/Efecto', 300, 200, 'Descarta esta carta de tu mano para hacer que el daño de batalla infligido por 1 monstruo de tu adversario a tus puntos de vida sea 0.', './imagenes/kuriboh.png'),
('Chica Maga Aspirante', 'Oscuridad', 1, 'Lanzador de Conjuros/Efecto', 500, 200, 'Cuando esta carta es Invocada: aplica estos efectos, en secuencia, dependiendo del número de ''Chica Maga Oscura'' en tu lado del campo o Cementerio.', './imagenes/maga_oscura.png'),
('Mago Oscuro', 'Oscuridad', 7, 'Lanzador de Conjuros', 2500, 2100, 'El lanzador de conjuros definitivo en cuanto a ataque y defensa se refiere.', './imagenes/Mago_oscuro.png'),
('Dragón Blanco de Ojos Azules', 'Luz', 8, 'Dragón', 3000, 2500, 'Un dragón legendario de destrucción. Potente de forma innata, muy pocos han visto esta criatura y han vivido para contarlo.', './imagenes/Dragon_blanco_ojos_azules.png'),
('Mago del Tiempo', 'Luz', 2, 'Lanzador de Conjuros/Efecto', 500, 400, 'Una vez por turno: puedes lanzar una moneda y elegir Cara o Cruz. Si aciertas, destruye todos los monstruos que controle tu adversario.', './imagenes/Mago_tiempo.png'),
('Cráneo Convocado', 'Oscuridad', 6, 'Demonio', 2500, 1200, 'Un demonio con poderes oscuros para confundir al enemigo. Entre los monstruos de Tipo Demonio, este monstruo alardea de considerable fuerza.', './imagenes/Craneo_suma.png'),
('Guerrero de Pizarra', 'Viento', 4, 'Demonio / Efecto', 1900, 400, 'VOLTEO: Esta carta gana 500 ATK y DEF. Si esta carta es destruida en batalla: el monstruo que la destruyó pierde 500 ATK y DEF.', './imagenes/Guerrero_de_pizarra.png'),
('Dragón Negro de Ojos Rojos', 'Oscuridad', 7, 'Dragón', 2400, 2000, 'Un dragón feroz con un ataque mortal. Posee un potencial oculto incalculable.', './imagenes/Dragon_negro_ojos_rojos.png');

-- Crea una sala inicial asociada al usuario YugiMoto_99.
INSERT IGNORE INTO salas_duelo (id_sala, id_anfitrion, ocupados, capacidad, estado)
SELECT 1, id_usuario, 1, 2, 'abierta'
FROM usuarios
WHERE nombre_usuario = 'YugiMoto_99';

-- ============================================================================
-- B. VISTA: vista_resumen_decks
-- Resume el estado del deck de cada usuario mediante JOINs, SUMA de copias,
-- cálculo de espacios restantes (sobre 40) y promedio de ATK.
-- ============================================================================
CREATE OR REPLACE VIEW vista_resumen_decks AS
SELECT
    u.id_usuario,
    u.nombre_usuario,
    d.id_deck,
    d.nombre_deck,
    COALESCE(SUM(dc.copias), 0) AS total_cartas,
    (40 - COALESCE(SUM(dc.copias), 0)) AS espacios_restantes,
    ROUND(COALESCE(AVG(c.atk), 0), 0) AS atk_promedio
FROM usuarios u
LEFT JOIN decks d ON d.id_usuario = u.id_usuario
LEFT JOIN deck_cartas dc ON dc.id_deck = d.id_deck
LEFT JOIN cartas c ON c.id_carta = dc.id_carta
GROUP BY u.id_usuario, u.nombre_usuario, d.id_deck, d.nombre_deck;

-- ============================================================================
-- C. TRIGGER: trg_auditoria_sala_duelo
-- Se ejecuta automáticamente DESPUÉS de actualizar una fila en salas_duelo.
-- Si cambia el estado o el número de ocupados, guarda un registro en
-- bitacora_duelos para mantener trazabilidad histórica.
-- ============================================================================
DROP TRIGGER IF EXISTS trg_auditoria_sala_duelo;

DELIMITER $$
CREATE TRIGGER trg_auditoria_sala_duelo
AFTER UPDATE ON salas_duelo
FOR EACH ROW
BEGIN
    IF OLD.estado <> NEW.estado OR OLD.ocupados <> NEW.ocupados THEN
        INSERT INTO bitacora_duelos (id_sala, estado_anterior, estado_nuevo, ocupados_nuevos)
        VALUES (NEW.id_sala, OLD.estado, NEW.estado, NEW.ocupados);
    END IF;
END$$
DELIMITER ;

-- ============================================================================
-- D. STORED PROCEDURE: sp_agregar_carta_deck
-- Encapsula la regla de negocio para agregar una carta al deck de un usuario:
--   1. Crea el deck si el usuario aún no tiene uno.
--   2. Verifica que el deck no supere las 40 cartas.
--   3. Verifica que no exceda 3 copias de la misma carta.
--   4. Inserta o incrementa en 1 las copias y devuelve el estado en OUT.
-- ============================================================================
DROP PROCEDURE IF EXISTS sp_agregar_carta_deck;

DELIMITER $$
CREATE PROCEDURE sp_agregar_carta_deck(
    IN p_id_usuario INT,
    IN p_id_carta INT,
    OUT p_resultado VARCHAR(120)
)
BEGIN
    DECLARE v_id_deck INT;
    DECLARE v_total_actual INT DEFAULT 0;
    DECLARE v_copias_carta INT DEFAULT 0;

    -- Busca el deck existente del usuario
    SELECT id_deck INTO v_id_deck
    FROM decks
    WHERE id_usuario = p_id_usuario
    LIMIT 1;

    -- Si no existe, lo crea automáticamente
    IF v_id_deck IS NULL THEN
        INSERT INTO decks (id_usuario) VALUES (p_id_usuario);
        SET v_id_deck = LAST_INSERT_ID();
    END IF;

    -- Calcula el total actual de cartas sumando copias
    SELECT COALESCE(SUM(copias), 0) INTO v_total_actual
    FROM deck_cartas
    WHERE id_deck = v_id_deck;

    -- Consulta cuántas copias ya tiene de esa carta específica
    SELECT COALESCE(copias, 0) INTO v_copias_carta
    FROM deck_cartas
    WHERE id_deck = v_id_deck AND id_carta = p_id_carta;

    -- Aplica reglas del juego
    IF v_total_actual >= 40 THEN
        SET p_resultado = 'ERROR: El deck ya tiene el maximo de 40 cartas.';
    ELSEIF v_copias_carta >= 3 THEN
        SET p_resultado = 'ERROR: Maximo 3 copias permitidas por carta.';
    ELSE
        INSERT INTO deck_cartas (id_deck, id_carta, copias)
        VALUES (v_id_deck, p_id_carta, 1)
        ON DUPLICATE KEY UPDATE copias = copias + 1;

        SET p_resultado = 'OK: Carta agregada al deck.';
    END IF;
END$$
DELIMITER ;

-- ============================================================================
-- E. TRANSACCIÓN: sp_unirse_a_sala
-- Ejecuta una operación crítica dentro de START TRANSACTION / COMMIT / ROLLBACK:
--   * Bloquea la fila con FOR UPDATE para evitar condiciones de carrera.
--   * Verifica existencia, estado y cupo disponible.
--   * Incrementa ocupados, actualiza estado a 'llena' si alcanzó capacidad,
--     y activa el trigger trg_auditoria_sala_duelo en bitacora_duelos.
--   * Si ocurre algún error SQL o validación falla, hace ROLLBACK.
-- ============================================================================
DROP PROCEDURE IF EXISTS sp_unirse_a_sala;

DELIMITER $$
CREATE PROCEDURE sp_unirse_a_sala(
    IN p_id_sala INT,
    OUT p_mensaje VARCHAR(120)
)
BEGIN
    DECLARE v_ocupados INT;
    DECLARE v_capacidad INT;
    DECLARE v_estado VARCHAR(20);

    -- Si ocurre cualquier excepción SQL, revierte la transacción completa
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_mensaje = 'ERROR: Transaccion revertida por fallo en BD.';
    END;

    START TRANSACTION;

    -- Bloquea el registro de la sala mientras se evalúa y actualiza
    SELECT ocupados, capacidad, estado
    INTO v_ocupados, v_capacidad, v_estado
    FROM salas_duelo
    WHERE id_sala = p_id_sala
    FOR UPDATE;

    IF v_estado IS NULL THEN
        ROLLBACK;
        SET p_mensaje = 'ERROR: La sala no existe.';
    ELSEIF v_estado <> 'abierta' OR v_ocupados >= v_capacidad THEN
        ROLLBACK;
        SET p_mensaje = 'ERROR: La sala no esta disponible.';
    ELSE
        UPDATE salas_duelo
        SET ocupados = v_ocupados + 1,
            estado = CASE
                WHEN (v_ocupados + 1) >= v_capacidad THEN 'llena'
                ELSE 'abierta'
            END
        WHERE id_sala = p_id_sala;

        COMMIT;
        SET p_mensaje = 'OK: Te uniste a la sala de duelo.';
    END IF;
END$$
DELIMITER ;

-- ============================================================================
-- F. CONTROL DE ACCESO (PRINCIPIO DE MÍNIMO PRIVILEGIO)
-- Crea un usuario exclusivo para la aplicación backend sin permisos DDL/admin.
-- ============================================================================
CREATE USER IF NOT EXISTS 'templo_app_user'@'localhost'
IDENTIFIED BY 'CambiarPorPasswordSeguroEnEnv!';

-- Solo permite leer/modificar datos (DML) y ejecutar procedimientos almacenados
GRANT SELECT, INSERT, UPDATE, DELETE, EXECUTE
ON templo_duelo_db.*
TO 'templo_app_user'@'localhost';

-- Revoca explícitamente permisos estructurales o administrativos
REVOKE CREATE, ALTER, DROP, INDEX, GRANT OPTION
ON templo_duelo_db.*
FROM 'templo_app_user'@'localhost';

FLUSH PRIVILEGES;

-- ============================================================================
-- G. CONSULTAS DE VERIFICACIÓN / PRUEBAS
-- Ejecuta estas líneas para comprobar que todo funciona correctamente.
-- ============================================================================
USE templo_duelo_db;

-- 1. Consultar la vista antes de agregar cartas
SELECT * FROM vista_resumen_decks;

-- 2. Probar procedimiento almacenado para agregar una carta al deck del usuario 1
CALL sp_agregar_carta_deck(1, 1, @res_deck);
SELECT @res_deck AS resultado_deck;

-- 3. Probar transacción para unirse a la sala 1 (también dispara el trigger)
CALL sp_unirse_a_sala(1, @res_sala);
SELECT @res_sala AS resultado_sala;

-- 4. Revisar que el trigger registró el cambio en bitacora_duelos
SELECT * FROM bitacora_duelos;

-- 5. Revisar la vista actualizada tras agregar carta
SELECT * FROM vista_resumen_decks;