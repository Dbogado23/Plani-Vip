-- ============================================================================
-- PLANI — ESQUEMA DE BASE DE DATOS EN SUPABASE (POSTGRESQL)
-- Pega y ejecuta este script completo en: Supabase -> SQL Editor -> New Query
-- ============================================================================

-- 1. Tabla de Sectores
CREATE TABLE IF NOT EXISTS public.sectores (
  id TEXT PRIMARY KEY,
  nombre TEXT NOT NULL,
  color TEXT NOT NULL DEFAULT '#2563eb',
  max_simultaneos INTEGER NOT NULL DEFAULT 1,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 2. Tabla de Personas (dias_base: array JSON de 7 booleanos, 0=Lun .. 6=Dom)
CREATE TABLE IF NOT EXISTS public.personas (
  id TEXT PRIMARY KEY,
  nombre TEXT NOT NULL,
  sector_id TEXT REFERENCES public.sectores(id) ON DELETE SET NULL,
  activo BOOLEAN NOT NULL DEFAULT true,
  dias_base JSONB NOT NULL DEFAULT '[true,true,true,true,true,false,false]'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 3. Tabla de Reglas Globales (fila única con id = 1)
CREATE TABLE IF NOT EXISTS public.reglas (
  id INTEGER PRIMARY KEY,
  inicio_descanso TEXT NOT NULL DEFAULT '09:00',
  fin_descanso TEXT NOT NULL DEFAULT '12:30',
  duracion_min INTEGER NOT NULL DEFAULT 30,
  max_global INTEGER NOT NULL DEFAULT 2,
  incompatibles JSONB NOT NULL DEFAULT '[]'::jsonb,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 4. Tabla de Registros Diarios (Histórico por fecha real para análisis)
CREATE TABLE IF NOT EXISTS public.registros_diarios (
  fecha DATE NOT NULL,
  persona_id TEXT NOT NULL REFERENCES public.personas(id) ON DELETE CASCADE,
  sector_id TEXT REFERENCES public.sectores(id) ON DELETE SET NULL,
  estado TEXT NOT NULL CHECK (estado IN ('trabaja', 'libre', 'falto')),
  franja_inicio TEXT,
  franja_fin TEXT,
  tuvo_conflicto BOOLEAN NOT NULL DEFAULT false,
  estado_descanso TEXT NOT NULL DEFAULT 'programado' CHECK (estado_descanso IN ('programado', 'completado', 'omitido')),
  manual_override BOOLEAN NOT NULL DEFAULT false,
  nota TEXT,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (fecha, persona_id)
);

-- Migración idempotente para bases existentes
ALTER TABLE public.registros_diarios
  ADD COLUMN IF NOT EXISTS estado_descanso TEXT NOT NULL DEFAULT 'programado',
  ADD COLUMN IF NOT EXISTS manual_override BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS nota TEXT;

-- 5. Configuración Operativa Diaria (Modo Alta Demanda y franjas bloqueadas por fecha)
CREATE TABLE IF NOT EXISTS public.config_diaria (
  fecha DATE PRIMARY KEY,
  alta_demanda BOOLEAN NOT NULL DEFAULT false,
  max_global_override INTEGER,
  duracion_override INTEGER,
  franjas_bloqueadas JSONB NOT NULL DEFAULT '[]'::jsonb,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Índices útiles para consultas rápidas por rango de fechas y reportes
CREATE INDEX IF NOT EXISTS idx_registros_fecha ON public.registros_diarios(fecha);
CREATE INDEX IF NOT EXISTS idx_registros_persona ON public.registros_diarios(persona_id);

-- ============================================================================
-- PERMISOS RLS (Acceso directo desde la Web App con la Anon Key)
-- ============================================================================
ALTER TABLE public.sectores ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.personas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reglas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.registros_diarios ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.config_diaria ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "allow_all_sectores" ON public.sectores;
CREATE POLICY "allow_all_sectores" ON public.sectores FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "allow_all_personas" ON public.personas;
CREATE POLICY "allow_all_personas" ON public.personas FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "allow_all_reglas" ON public.reglas;
CREATE POLICY "allow_all_reglas" ON public.reglas FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "allow_all_registros" ON public.registros_diarios;
CREATE POLICY "allow_all_registros" ON public.registros_diarios FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "allow_all_config_diaria" ON public.config_diaria;
CREATE POLICY "allow_all_config_diaria" ON public.config_diaria FOR ALL USING (true) WITH CHECK (true);

-- ============================================================================
-- VISTA DE ANÁLISIS HISTÓRICO (Para que el administrador revise en Supabase)
-- ============================================================================
CREATE OR REPLACE VIEW public.resumen_asistencia_persona AS
SELECT
  p.nombre,
  s.nombre AS sector,
  COUNT(*) FILTER (WHERE r.estado = 'trabaja') AS dias_trabajados,
  COUNT(*) FILTER (WHERE r.estado = 'falto') AS total_faltas,
  COUNT(*) FILTER (WHERE r.estado = 'trabaja' AND r.estado_descanso = 'completado') AS descansos_completados,
  COUNT(*) FILTER (WHERE r.estado = 'trabaja' AND r.estado_descanso = 'omitido') AS descansos_omitidos,
  COUNT(*) FILTER (WHERE r.tuvo_conflicto = true) AS descansos_con_conflicto,
  MIN(r.fecha) AS desde_fecha,
  MAX(r.fecha) AS hasta_fecha
FROM public.registros_diarios r
JOIN public.personas p ON p.id = r.persona_id
LEFT JOIN public.sectores s ON s.id = r.sector_id
GROUP BY p.nombre, s.nombre
ORDER BY total_faltas DESC, p.nombre ASC;