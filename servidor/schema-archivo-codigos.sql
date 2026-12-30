-- Archivo Epstein: Verdad Documentada v1.8 — 🎁 CÓDIGOS DE REGALO
-- Tablas archivo_* en el servidor Supabase COMPARTIDO ya existente de
-- Héctor Valencia (proyecto consentidogs, el mismo de archivo_dueno /
-- archivo_presencia de schema-archivo.sql). No crea servidor nuevo y no
-- toca ninguna tabla de las otras apps.
-- © 2026 Héctor Valencia. Pegar completo en Supabase > SQL Editor > Run.
-- Requiere haber corrido antes servidor/schema-archivo.sql (archivo_dueno
-- con el PIN de Héctor ya reclamado).
--
-- Cómo funciona:
-- 👑 Solo Héctor, con su PIN de dueño (verificado contra archivo_dueno,
--    bcrypt vía pgcrypto), genera / lista / apaga códigos.
-- 🎁 El código es corto tipo AE-XXXX-XXXX para mandar por WhatsApp.
--    En la tabla NO se guarda el código en claro: solo su hash SHA-256
--    (codigo_hash, único) y una máscara AE-••••-XXXX para reconocerlo
--    en la lista. El código completo se muestra UNA vez al generarlo;
--    si se pierde, se apaga y se genera otro.
-- 🙋 Cualquiera puede canjear con archivo_codigo_canjear(codigo): el
--    canje es atómico (un solo UPDATE con condiciones), así dos
--    celulares a la vez no pueden gastar el mismo último uso.
-- ⏳ duracion_dias = cuánto dura el plan regalado (30 / 180 / 365, o
--    null = sin vencimiento). vence = fecha límite para CANJEAR el
--    código (creado + duracion_dias; null si es sin vencimiento).
--    El plan empieza a contar desde el día del canje, en ese celular.
-- 🔒 RLS sin lectura pública: nadie lee ni escribe la tabla directo;
--    todo pasa por las funciones SECURITY DEFINER de abajo.
-- Nota: en Supabase pgcrypto vive en el esquema extensions.

create extension if not exists pgcrypto;

create table if not exists public.archivo_codigos (
  id bigint generated always as identity primary key,
  codigo_hash text not null unique,
  codigo_mascara text not null,
  plan text not null check (plan in ('vecino','familia','negocio')),
  duracion_dias integer check (duracion_dias is null or duracion_dias in (30,180,365)),
  usos_max integer not null default 1 check (usos_max in (1,5,10)),
  usos integer not null default 0 check (usos >= 0),
  nota text not null default '' check (char_length(nota) <= 120),
  activo boolean not null default true,
  creado timestamptz not null default now(),
  vence timestamptz
);
create index if not exists archivo_codigos_creado_idx
  on public.archivo_codigos (creado desc);

alter table public.archivo_codigos enable row level security;
revoke all on public.archivo_codigos from public, anon, authenticated;

-- Verificación del PIN de dueño contra archivo_dueno (uso interno).
create or replace function public.archivo_codigo_pin_ok(p_pin text)
returns boolean language sql security definer
set search_path = public, extensions as $$
  select exists (
    select 1 from public.archivo_dueno
    where id = 1 and p_pin is not null and pin_hash = crypt(p_pin, pin_hash)
  );
$$;

-- 👑 Generar un código de regalo. Solo con PIN de dueño correcto.
-- Devuelve el código completo UNA vez (en la tabla queda solo el hash).
create or replace function public.archivo_codigo_generar(
  p_pin text, p_plan text, p_duracion_dias integer default 30,
  p_usos_max integer default 1, p_nota text default '')
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_alfabeto constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_codigo text;
  v_hash text;
  v_bytes bytea;
  v_i integer;
  v_intento integer := 0;
  v_vence timestamptz;
begin
  if not public.archivo_codigo_pin_ok(p_pin) then
    return jsonb_build_object('ok', false, 'error', 'pin',
      'mensaje', 'PIN de dueño incorrecto. Solo Héctor puede generar códigos.');
  end if;
  if p_plan not in ('vecino','familia','negocio') then
    return jsonb_build_object('ok', false, 'error', 'plan',
      'mensaje', 'Ese plan no existe. Elige Vecino, Familia o Negocio-Escuela.');
  end if;
  if p_duracion_dias is not null and p_duracion_dias not in (30,180,365) then
    return jsonb_build_object('ok', false, 'error', 'duracion',
      'mensaje', 'Duración no válida: 30 días, 6 meses, 1 año o sin vencimiento.');
  end if;
  if coalesce(p_usos_max, 1) not in (1,5,10) then
    return jsonb_build_object('ok', false, 'error', 'usos',
      'mensaje', 'Usos no válidos: 1, 5 o 10.');
  end if;
  v_vence := case when p_duracion_dias is null then null
                  else now() + make_interval(days => p_duracion_dias) end;
  loop
    v_intento := v_intento + 1;
    v_bytes := gen_random_bytes(8);
    v_codigo := 'AE-';
    for v_i in 0..7 loop
      if v_i = 4 then v_codigo := v_codigo || '-'; end if;
      v_codigo := v_codigo || substr(v_alfabeto,
        1 + (get_byte(v_bytes, v_i) % char_length(v_alfabeto)), 1);
    end loop;
    v_hash := encode(digest(v_codigo, 'sha256'), 'hex');
    exit when not exists (select 1 from public.archivo_codigos
                          where codigo_hash = v_hash);
    if v_intento > 50 then
      return jsonb_build_object('ok', false, 'error', 'azar',
        'mensaje', 'No se pudo generar el código, inténtalo de nuevo.');
    end if;
  end loop;
  insert into public.archivo_codigos
    (codigo_hash, codigo_mascara, plan, duracion_dias, usos_max, nota, vence)
  values
    (v_hash, 'AE-••••-' || right(v_codigo, 4), p_plan, p_duracion_dias,
     coalesce(p_usos_max, 1), left(btrim(coalesce(p_nota, '')), 120), v_vence);
  return jsonb_build_object('ok', true, 'codigo', v_codigo,
    'plan', p_plan, 'duracion_dias', p_duracion_dias,
    'usos_max', coalesce(p_usos_max, 1), 'vence', v_vence,
    'mensaje', 'Código generado. Guárdalo y mándalo ahorita: por seguridad no se vuelve a mostrar completo.');
end;
$$;

-- 👑 Lista de códigos generados (máscara, nunca el código completo).
create or replace function public.archivo_codigo_listar(p_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
begin
  if not public.archivo_codigo_pin_ok(p_pin) then return null; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', c.id, 'mascara', c.codigo_mascara, 'plan', c.plan,
      'duracion_dias', c.duracion_dias, 'usos', c.usos,
      'usos_max', c.usos_max, 'nota', c.nota, 'activo', c.activo,
      'creado', c.creado, 'vence', c.vence,
      'estado', case
        when not c.activo then 'apagado'
        when c.vence is not null and c.vence <= now() then 'vencido'
        when c.usos >= c.usos_max then 'sin_usos'
        else 'activo' end)
      order by c.creado desc)
    from (select * from public.archivo_codigos
          order by creado desc limit 200) c), '[]'::jsonb);
end;
$$;

-- 👑 Apagar un código. Acepta el código completo (AE-XXXX-XXXX) o el
-- identificador de la lista con formato #<id> (la lista no trae el
-- código completo, solo la máscara). Solo con PIN de dueño correcto.
create or replace function public.archivo_codigo_apagar(p_pin text, p_codigo text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_cod text := upper(btrim(coalesce(p_codigo, '')));
  v_filas integer;
begin
  if not public.archivo_codigo_pin_ok(p_pin) then
    return jsonb_build_object('ok', false, 'error', 'pin',
      'mensaje', 'PIN de dueño incorrecto. Solo Héctor puede apagar códigos.');
  end if;
  if v_cod ~ '^#[0-9]+$' then
    update public.archivo_codigos set activo = false
     where id = substring(v_cod from 2)::bigint;
  else
    update public.archivo_codigos set activo = false
     where codigo_hash = encode(digest(v_cod, 'sha256'), 'hex');
  end if;
  get diagnostics v_filas = row_count;
  if v_filas = 0 then
    return jsonb_build_object('ok', false, 'error', 'no_existe',
      'mensaje', 'Ese código no existe. Revisa la lista e inténtalo de nuevo.');
  end if;
  return jsonb_build_object('ok', true,
    'mensaje', 'Código apagado. Ya nadie lo puede canjear.');
end;
$$;

-- 🎁 Canjear un código de regalo (público, sin PIN). Atómico: el UPDATE
-- solo suma el uso si el código está activo, con usos y no vencido.
create or replace function public.archivo_codigo_canjear(p_codigo text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_cod text := upper(btrim(coalesce(p_codigo, '')));
  v_hash text;
  v_fila public.archivo_codigos%rowtype;
begin
  if v_cod !~ '^AE-[A-Z0-9]{4}-[A-Z0-9]{4}$' then
    return jsonb_build_object('ok', false, 'error', 'formato',
      'mensaje', 'Ese código no se ve completo. Debe verse así: AE-XXXX-XXXX. Revisa que esté bien escrito.');
  end if;
  v_hash := encode(digest(v_cod, 'sha256'), 'hex');
  update public.archivo_codigos
     set usos = usos + 1
   where codigo_hash = v_hash
     and activo
     and usos < usos_max
     and (vence is null or vence > now())
  returning * into v_fila;
  if found then
    return jsonb_build_object('ok', true, 'plan', v_fila.plan,
      'duracion_dias', v_fila.duracion_dias,
      'mensaje', '¡Listo! Tu pase de regalo quedó activo en este celular.');
  end if;
  -- No se pudo canjear: decir derecho por qué.
  select * into v_fila from public.archivo_codigos where codigo_hash = v_hash;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'invalido',
      'mensaje', 'Ese código no es válido. Revisa que esté bien escrito, sin espacios.');
  elsif not v_fila.activo then
    return jsonb_build_object('ok', false, 'error', 'apagado',
      'mensaje', 'Ese código está apagado por el dueño. Pídele a Héctor uno nuevo.');
  elsif v_fila.vence is not null and v_fila.vence <= now() then
    return jsonb_build_object('ok', false, 'error', 'vencido',
      'mensaje', 'Ese código ya venció. Pídele a Héctor uno nuevo.');
  else
    return jsonb_build_object('ok', false, 'error', 'sin_usos',
      'mensaje', 'Ese código ya se usó todas sus veces. Pídele a Héctor uno nuevo.');
  end if;
end;
$$;

revoke all on function public.archivo_codigo_pin_ok(text) from public, anon, authenticated;
revoke all on function public.archivo_codigo_generar(text,text,integer,integer,text) from public;
revoke all on function public.archivo_codigo_listar(text) from public;
revoke all on function public.archivo_codigo_apagar(text,text) from public;
revoke all on function public.archivo_codigo_canjear(text) from public;
grant execute on function public.archivo_codigo_generar(text,text,integer,integer,text) to anon, authenticated;
grant execute on function public.archivo_codigo_listar(text) to anon, authenticated;
grant execute on function public.archivo_codigo_apagar(text,text) to anon, authenticated;
grant execute on function public.archivo_codigo_canjear(text) to anon, authenticated;
