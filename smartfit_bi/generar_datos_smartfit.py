#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
generar_datos_smartfit.py
=========================
Generador de DATOS SIMULADOS para el proyecto de Inteligencia de Negocios
(UNMSM - FISI). Caso académico inspirado en el modelo de negocio de Smart Fit
Perú (planes Smart/Black, inscripción + mensualidad + anualidad, cobro
automático con tarjeta, red de sedes en Lima). NO son datos reales de la empresa.

Simula el sistema transaccional (OLTP) de la cadena y exporta un extracto de
2024-01-01 a 2025-12-31 en CSV, listo para cargarse en SQL Server y luego
procesarse con ETL (SSIS) hacia el Data Mart.

Uso:
    python generar_datos_smartfit.py                 # escala por defecto
    python generar_datos_smartfit.py --escala 0.5    # la mitad de volumen
    python generar_datos_smartfit.py --salida datos  # carpeta de salida

Reglas de negocio simuladas (resumen; ver README.md):
  * Altas con estacionalidad (pico en enero "propósito de año nuevo", baja en
    diciembre), menos altas los domingos, boost por promociones y aperturas.
  * Plan Smart = solo su sede base. Plan Black = cualquier sede (~20% de sus
    visitas son en otra sede).
  * Cobro mensual en la fecha aniversario; ~5% de cobros rechazados; hasta 3
    intentos (cada 3 días); si fallan los 3 -> baja por morosidad.
  * Bajas voluntarias más probables en los primeros meses, en socios que
    asisten poco y que viven lejos de la sede. Antes de darse de baja, el
    socio reduce su asistencia (señal útil para predicción de churn).
  * Cambios de plan (Smart -> Black y viceversa) y reactivaciones.
  * Asistencias con horas pico (6-9 a.m. y 6-9 p.m.), menos los fines de semana.
  * Errores de calidad SEMBRADOS a propósito para practicar el ETL.
"""
import argparse
import os
from datetime import date, datetime, timedelta

import numpy as np
import pandas as pd

# --------------------------------------------------------------------------
# Parámetros generales
# --------------------------------------------------------------------------
SEMILLA = 2026
INICIO_SIM = date(2020, 1, 1)      # simulación con "calentamiento" previo
INICIO_EXT = date(2024, 1, 1)      # inicio del extracto exportado
FIN_EXT = date(2025, 12, 31)       # fin del extracto exportado

ALTAS_BASE = 0.95                  # altas/día de una sede de aforo medio
VISITAS_SEMANA_MEDIA = 2.1         # media de visitas por semana por socio

# --------------------------------------------------------------------------
# Catálogos
# --------------------------------------------------------------------------
# id, nombre, distrito, zona, aforo, fecha_apertura, horario_lv, horario_sd
SEDES = [
    (1,  "Miraflores Larco",       "Miraflores",       "Lima Moderna", 420, "2016-03-10"),
    (2,  "Miraflores Benavides",   "Miraflores",       "Lima Moderna", 350, "2018-07-02"),
    (3,  "San Isidro Camino Real", "San Isidro",       "Lima Moderna", 380, "2017-05-15"),
    (4,  "Surco Primavera",        "Santiago de Surco","Lima Moderna", 400, "2017-11-20"),
    (5,  "Surco Caminos del Inca", "Santiago de Surco","Lima Moderna", 330, "2019-02-04"),
    (6,  "San Borja Aviación",     "San Borja",        "Lima Moderna", 360, "2018-03-12"),
    (7,  "Jesús María Salaverry",  "Jesús María",      "Lima Moderna", 340, "2019-08-19"),
    (8,  "Lince Arequipa",         "Lince",            "Lima Moderna", 300, "2020-02-10"),
    (9,  "San Miguel La Marina",   "San Miguel",       "Lima Moderna", 390, "2018-10-01"),
    (10, "Pueblo Libre Sucre",     "Pueblo Libre",     "Lima Moderna", 280, "2021-06-14"),
    (11, "Los Olivos Plaza Norte", "Los Olivos",       "Lima Norte",   450, "2018-05-21"),
    (12, "Los Olivos Naranjal",    "Los Olivos",       "Lima Norte",   320, "2021-09-06"),
    (13, "Independencia Mega",     "Independencia",    "Lima Norte",   360, "2019-04-08"),
    (14, "SMP Fiori",              "San Martín de Porres", "Lima Norte", 340, "2022-03-07"),
    (15, "Ate Puruchuco",          "Ate",              "Lima Este",    380, "2019-11-11"),
    (16, "SJL Próceres",           "San Juan de Lurigancho", "Lima Este", 410, "2024-04-15"),
    (17, "La Molina Javier Prado", "La Molina",        "Lima Este",    300, "2020-09-14"),
    (18, "Chorrillos Huaylas",     "Chorrillos",       "Lima Sur",     320, "2024-09-02"),
    (19, "SJM Atocongo",           "San Juan de Miraflores", "Lima Sur", 390, "2025-03-03"),
    (20, "Callao La Perla",        "Callao",           "Callao",       330, "2025-08-18"),
]

# Probabilidad de elegir Black según zona (más Black en Lima Moderna)
P_BLACK_ZONA = {"Lima Moderna": 0.38, "Lima Norte": 0.24, "Lima Este": 0.28,
                "Lima Sur": 0.24, "Callao": 0.26}

PLANES = [  # id, codigo, nombre, acceso_multisede, clases_grupales, invitados_mes
    (1, "SMART", "Plan Smart", 0, 0, 0),
    (2, "BLACK", "Plan Black", 1, 1, 5),
]
# Historial de precios (S/) — supuesto: reajuste en marzo 2025
PRECIOS = [  # id, id_plan, concepto, precio, vigente_desde, vigente_hasta
    (1, 1, "MENSUALIDAD", 89.90,  "2020-01-01", "2025-02-28"),
    (2, 1, "MENSUALIDAD", 99.90,  "2025-03-01", None),
    (3, 2, "MENSUALIDAD", 119.90, "2020-01-01", "2025-02-28"),
    (4, 2, "MENSUALIDAD", 129.90, "2025-03-01", None),
    (5, 1, "INSCRIPCION", 49.90,  "2020-01-01", None),
    (6, 2, "INSCRIPCION", 49.90,  "2020-01-01", None),
    (7, 1, "ANUALIDAD",   69.90,  "2020-01-01", None),
    (8, 2, "ANUALIDAD",   69.90,  "2020-01-01", None),
]

# Promociones (se generan por año). dto_insc y dto_mes1 = % de descuento
def construir_promociones():
    promos = [(1, "SIN_PROMO", "Sin promoción", None, None, 0, 0)]
    pid = 2
    for anio in (2020, 2021, 2022, 2023, 2024, 2025):
        promos.append((pid, f"ANIO_NUEVO_{anio}", f"Reto Año Nuevo {anio}",
                       f"{anio}-01-01", f"{anio}-02-15", 100, 0)); pid += 1
        promos.append((pid, f"CYBER_FIT_{anio}", f"Cyber Fit {anio}",
                       f"{anio}-07-15", f"{anio}-07-31", 100, 50)); pid += 1
        promos.append((pid, f"BLACK_FRIDAY_{anio}", f"Black Friday {anio}",
                       f"{anio}-11-24", f"{anio}-11-30", 100, 30)); pid += 1
    promos.append((pid, "INAUGURACION", "Inauguración de sede (30 días)",
                   None, None, 100, 50))
    return promos

PROMOS = construir_promociones()
ID_PROMO_INAUG = PROMOS[-1][0]

NOMBRES_M = ["José", "Luis", "Carlos", "Juan", "Jorge", "Miguel", "Diego", "Renzo",
             "Piero", "Kevin", "Bryan", "Gerson", "Álvaro", "Sebastián", "Mateo",
             "Rodrigo", "Fernando", "Ricardo", "Andrés", "Christian", "Jhon", "Paolo",
             "Gustavo", "Marco", "Raúl", "Eduardo", "Víctor", "Joel", "Franco", "Ángel"]
NOMBRES_F = ["María", "Rosa", "Ana", "Lucía", "Valeria", "Camila", "Daniela", "Andrea",
             "Fiorella", "Milagros", "Gabriela", "Alejandra", "Carla", "Diana", "Karen",
             "Sofía", "Ximena", "Paola", "Claudia", "Mariana", "Kiara", "Brenda",
             "Patricia", "Jimena", "Natalia", "Estefany", "Lizbeth", "Rocío", "Gianella", "Melissa"]
APELLIDOS = ["Quispe", "Flores", "Sánchez", "Rodríguez", "García", "Rojas", "Huamán",
             "Mendoza", "Torres", "Ramírez", "Chávez", "Vargas", "Castillo", "Mamani",
             "Espinoza", "Díaz", "López", "Gutiérrez", "Ramos", "Vásquez", "Castro",
             "Romero", "Salazar", "Cruz", "Paredes", "Cárdenas", "Ccahuana", "Palomino",
             "Vílchez", "Zevallos", "Aguilar", "Medina", "Herrera", "Alvarado", "Soto",
             "Navarro", "Córdova", "Silva", "Ponce", "Valdivia"]

DISTRITOS_EXTRA = ["Barranco", "Magdalena del Mar", "Breña", "Lima Cercado", "Rímac",
                   "Comas", "Carabayllo", "Puente Piedra", "Santa Anita", "El Agustino",
                   "Villa El Salvador", "Villa María del Triunfo", "Surquillo", "La Victoria",
                   "Bellavista", "Ventanilla"]

# --------------------------------------------------------------------------
# Factores de estacionalidad
# --------------------------------------------------------------------------
F_MES_ALTAS = {1: 1.95, 2: 1.40, 3: 1.25, 4: 1.00, 5: 0.95, 6: 0.85,
               7: 0.95, 8: 0.90, 9: 1.00, 10: 0.95, 11: 0.90, 12: 0.60}
F_DOW_ALTAS = [1.30, 1.15, 1.05, 1.00, 0.90, 0.85, 0.60]          # lun..dom
F_MES_VISITAS = {1: 1.15, 2: 1.10, 3: 1.05, 4: 1.00, 5: 1.00, 6: 0.95,
                 7: 0.90, 8: 0.95, 9: 1.00, 10: 1.00, 11: 0.95, 12: 0.80}
F_DOW_VISITAS = np.array([1.15, 1.10, 1.10, 1.05, 0.95, 0.75, 0.50])
F_MES_BAJAS = {1: 0.80, 2: 0.95, 3: 1.00, 4: 1.00, 5: 1.00, 6: 1.05,
               7: 1.10, 8: 1.00, 9: 1.00, 10: 1.00, 11: 1.05, 12: 1.30}


# --------------------------------------------------------------------------
# Utilidades de fechas
# --------------------------------------------------------------------------
def d(s):
    return date.fromisoformat(s) if s else None


def sumar_meses(f, n):
    m = f.month - 1 + n
    a = f.year + m // 12
    m = m % 12 + 1
    ultimo = [31, 29 if (a % 4 == 0 and (a % 100 != 0 or a % 400 == 0)) else 28,
              31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1]
    return date(a, m, min(f.day, ultimo))


def precio(id_plan, concepto, f):
    for _, p, c, monto, desde, hasta in PRECIOS:
        if p == id_plan and c == concepto and d(desde) <= f and (hasta is None or f <= d(hasta)):
            return monto
    raise ValueError("Precio no encontrado")


def promo_vigente(f, sede_apertura):
    if 0 <= (f - sede_apertura).days < 30:
        return ID_PROMO_INAUG
    for pid, cod, _, desde, hasta, _, _ in PROMOS[1:-1]:
        if d(desde) <= f <= d(hasta):
            return pid
    return 1


PROMO_DTO = {p[0]: (p[5], p[6]) for p in PROMOS}


# --------------------------------------------------------------------------
# Simulación
# --------------------------------------------------------------------------
class Simulador:
    def __init__(self, escala, rng):
        self.rng = rng
        self.escala = escala
        self.sedes = pd.DataFrame(SEDES, columns=["id_sede", "nombre_sede", "distrito",
                                                  "zona", "aforo", "fecha_apertura"])
        self.sedes["fecha_apertura"] = self.sedes["fecha_apertura"].map(d)
        self.aforo_medio = self.sedes["aforo"].mean()
        self.socios = []
        self.membresias = []
        self.pagos = []
        self.dnis = set()
        self.sig_socio = 1
        self.sig_memb = 1
        self.sig_pago = 1

    # ---------- personas
    def nuevo_dni(self):
        while True:
            dni = f"{self.rng.integers(10_000_000, 79_999_999):08d}"
            if dni not in self.dnis:
                self.dnis.add(dni)
                return dni

    def crear_socio(self, f_alta, sede):
        rng = self.rng
        sexo = "M" if rng.random() < 0.53 else "F"
        nombre = rng.choice(NOMBRES_M if sexo == "M" else NOMBRES_F)
        ap1, ap2 = rng.choice(APELLIDOS, 2)
        edad = int(np.clip(rng.choice([rng.integers(18, 25), rng.integers(25, 35),
                                        rng.integers(35, 45), rng.integers(45, 60),
                                        rng.integers(60, 72)],
                                       p=[0.25, 0.38, 0.22, 0.12, 0.03]), 18, 75))
        f_nac = f_alta - timedelta(days=int(edad * 365.25 + rng.integers(0, 365)))
        cerca = rng.random() < 0.68
        if cerca:
            distrito = sede.distrito
        else:
            misma_zona = self.sedes[self.sedes.zona == sede.zona].distrito.unique().tolist()
            distrito = rng.choice(misma_zona + DISTRITOS_EXTRA)
            cerca = distrito == sede.distrito
        # Perfil de comportamiento (oculto: no se exporta)
        intensidad = float(np.clip(rng.gamma(2.2, VISITAS_SEMANA_MEDIA / 2.2), 0.2, 6.0))
        franja_pref = rng.choice(["MANIANA", "MEDIODIA", "NOCHE"], p=[0.38, 0.14, 0.48])
        canal = rng.choice(["WEB", "APP", "SEDE"], p=[0.55, 0.27, 0.18])
        metodo = rng.choice(["TARJETA_CREDITO", "TARJETA_DEBITO"], p=[0.62, 0.38])
        riesgo_pago = rng.random() < 0.08   # ~8% de socios con tarjeta problemática
        s = dict(id_socio=self.sig_socio, dni=self.nuevo_dni(), nombres=nombre,
                 apellido_paterno=ap1, apellido_materno=ap2, sexo=sexo,
                 fecha_nacimiento=f_nac, distrito_residencia=distrito,
                 email=None, telefono=f"9{rng.integers(10_000_000, 99_999_999)}",
                 fecha_registro=f_alta, id_sede_base=int(sede.id_sede),
                 canal_registro=canal,
                 _intensidad=intensidad, _franja=franja_pref, _cerca=cerca,
                 _metodo=metodo, _edad=edad, _riesgo=riesgo_pago)
        usuario = (nombre[0] + ap1).lower()
        for a, b in zip("áéíóúñ", "aeioun"):
            usuario = usuario.replace(a, b)
        s["email"] = f"{usuario}{rng.integers(1, 999)}@{rng.choice(['gmail.com', 'hotmail.com', 'outlook.com', 'yahoo.es'])}"
        self.sig_socio += 1
        self.socios.append(s)
        return s

    # ---------- pagos
    def cobrar(self, memb, socio, f, concepto, monto, id_promo):
        """Registra intentos de cobro. Devuelve fecha de aprobación o None (morosidad)."""
        p_rech = 0.035 if socio["_metodo"] == "TARJETA_CREDITO" else 0.06
        if socio["_riesgo"]:
            p_rech = 0.32
        for intento in (1, 2, 3):
            fi = f + timedelta(days=3 * (intento - 1))
            ok = self.rng.random() > p_rech * (1.6 if intento > 1 else 1.0)
            self.pagos.append(dict(id_pago=self.sig_pago, id_membresia=memb["id_membresia"],
                                   id_socio=socio["id_socio"], fecha_pago=fi,
                                   concepto=concepto, monto=round(monto, 2),
                                   metodo_pago=socio["_metodo"], nro_intento=intento,
                                   estado="APROBADO" if ok else "RECHAZADO",
                                   id_promocion=id_promo))
            self.sig_pago += 1
            if ok:
                return fi
        return None

    def nueva_membresia(self, socio, id_plan, f_ini, id_promo, tipo):
        m = dict(id_membresia=self.sig_memb, id_socio=socio["id_socio"], id_plan=id_plan,
                 id_sede_base=socio["id_sede_base"], fecha_inicio=f_ini, fecha_fin=None,
                 tipo_inicio=tipo, motivo_fin=None, id_promocion=id_promo,
                 _baja_voluntaria=False)
        self.sig_memb += 1
        self.membresias.append(m)
        return m

    # ---------- ciclo de vida de un socio
    def ciclo_vida(self, socio, f_alta, sede, tipo="ALTA"):
        rng = self.rng
        p_black = P_BLACK_ZONA[sede.zona] + (0.06 if socio["_intensidad"] > 3 else 0)
        id_plan = 2 if rng.random() < p_black else 1
        id_promo = promo_vigente(f_alta, sede.fecha_apertura)
        dto_insc, dto_mes1 = PROMO_DTO[id_promo]
        memb = self.nueva_membresia(socio, id_plan, f_alta, id_promo, tipo)

        # Cobro inicial: inscripción (si no es reactivación) + primera mensualidad
        if tipo == "ALTA":
            self.cobrar(memb, socio, f_alta, "INSCRIPCION",
                        precio(id_plan, "INSCRIPCION", f_alta) * (1 - dto_insc / 100), id_promo)
        ok = self.cobrar(memb, socio, f_alta, "MENSUALIDAD",
                         precio(id_plan, "MENSUALIDAD", f_alta) * (1 - dto_mes1 / 100), id_promo)
        if ok is None:
            memb["fecha_fin"] = f_alta + timedelta(days=6)
            memb["motivo_fin"] = "PAGO_INICIAL_RECHAZADO"
            return

        inicio_ciclo = f_alta     # fecha base para aniversarios
        k_total = 0               # meses de antigüedad total del socio
        k = 0
        while True:
            k += 1
            k_total += 1
            f_aniv = sumar_meses(inicio_ciclo, k)
            if f_aniv > FIN_EXT:
                return  # membresía vigente al cierre del extracto

            # --- baja voluntaria
            base = (0.105 if k_total == 1 else 0.090 if k_total == 2 else
                    0.075 if k_total == 3 else 0.055 if k_total <= 6 else 0.038)
            f_int = float(np.clip((VISITAS_SEMANA_MEDIA / socio["_intensidad"]) ** 0.85, 0.35, 3.0))
            f_cerca = 0.80 if socio["_cerca"] else 1.30
            f_plan = 0.90 if memb["id_plan"] == 2 else 1.0
            p = base * f_int * f_cerca * f_plan * F_MES_BAJAS[f_aniv.month]
            if rng.random() < p:
                memb["fecha_fin"] = f_aniv
                memb["motivo_fin"] = "BAJA_VOLUNTARIA"
                memb["_baja_voluntaria"] = True
                self.posible_reactivacion(socio, f_aniv, sede)
                return

            # --- cambio de plan
            cambio = None
            if memb["id_plan"] == 1 and rng.random() < 0.013 * (1.5 if socio["_intensidad"] > 3 else 1):
                cambio = 2
            elif memb["id_plan"] == 2 and rng.random() < 0.007:
                cambio = 1
            if cambio:
                memb["fecha_fin"] = f_aniv
                memb["motivo_fin"] = "CAMBIO_PLAN"
                memb = self.nueva_membresia(socio, cambio, f_aniv, 1,
                                            "UPGRADE" if cambio == 2 else "DOWNGRADE")
                inicio_ciclo, k = f_aniv, 0

            # --- anualidad (supuesto: mes 2 y luego cada 12 meses)
            if k_total % 12 == 2:
                self.cobrar(memb, socio, f_aniv, "ANUALIDAD",
                            precio(memb["id_plan"], "ANUALIDAD", f_aniv), 1)

            # --- mensualidad
            ok = self.cobrar(memb, socio, f_aniv, "MENSUALIDAD",
                             precio(memb["id_plan"], "MENSUALIDAD", f_aniv), 1)
            if ok is None:
                memb["fecha_fin"] = f_aniv + timedelta(days=6)
                memb["motivo_fin"] = "BAJA_MOROSIDAD"
                self.posible_reactivacion(socio, memb["fecha_fin"], sede)
                return

    def posible_reactivacion(self, socio, f_baja, sede):
        if self.rng.random() < 0.14:
            f_vuelta = f_baja + timedelta(days=int(self.rng.integers(45, 330)))
            if f_vuelta <= FIN_EXT:
                self.ciclo_vida(socio, f_vuelta, sede, tipo="REACTIVACION")

    # ---------- altas diarias
    def simular_altas(self):
        f = INICIO_SIM
        while f <= FIN_EXT:
            for sede in self.sedes.itertuples():
                if f < sede.fecha_apertura:
                    continue
                dias_ab = (f - sede.fecha_apertura).days
                tasa = (ALTAS_BASE * self.escala * (sede.aforo / self.aforo_medio)
                        * F_MES_ALTAS[f.month] * F_DOW_ALTAS[f.weekday()])
                if dias_ab < 30:
                    tasa *= 3.2
                elif dias_ab < 120:
                    tasa *= 1.5
                if promo_vigente(f, sede.fecha_apertura) not in (1, ID_PROMO_INAUG):
                    tasa *= 1.35
                for _ in range(self.rng.poisson(tasa)):
                    socio = self.crear_socio(f, sede)
                    self.ciclo_vida(socio, f, sede)
            f += timedelta(days=1)

    # ---------- asistencias
    def simular_asistencias(self):
        rng = self.rng
        socios = {s["id_socio"]: s for s in self.socios}
        sedes = self.sedes.set_index("id_sede")
        sedes_ids = sedes.index.to_numpy()
        zona_de = sedes["zona"].to_dict()
        apert = {i: sedes.loc[i, "fecha_apertura"] for i in sedes_ids}
        filas = []
        sig = 1
        for m in self.membresias:
            ini = max(m["fecha_inicio"], INICIO_EXT)
            fin = (FIN_EXT + timedelta(days=1)) if pd.isna(m["fecha_fin"]) else m["fecha_fin"]
            if m["motivo_fin"] in ("BAJA_MOROSIDAD", "PAGO_INICIAL_RECHAZADO"):
                fin = fin - timedelta(days=6)
            if fin <= ini:
                continue
            s = socios[m["id_socio"]]
            dias = pd.date_range(ini, fin - timedelta(days=1), freq="D")
            n = len(dias)
            if n == 0:
                continue
            dow = dias.dayofweek.to_numpy()
            mes = dias.month.to_numpy()
            p = (s["_intensidad"] / 7.0) * F_DOW_VISITAS[dow] * np.vectorize(F_MES_VISITAS.get)(mes)
            antig = (dias - pd.Timestamp(m["fecha_inicio"])).days.to_numpy()
            p = np.where(antig < 30, p * 1.25, p)
            if m["_baja_voluntaria"]:
                dias_a_baja = (pd.Timestamp(fin) - dias).days.to_numpy()
                p = np.where(dias_a_baja <= 35, p * 0.40, p)
            p = np.clip(p, 0, 0.92)
            asiste = rng.random(n) < p
            if not asiste.any():
                continue
            dias_v = dias[asiste]
            dow_v = dow[asiste]
            nv = len(dias_v)
            # sede de la visita
            sede_v = np.full(nv, m["id_sede_base"])
            if m["id_plan"] == 2:
                otra = rng.random(nv) < 0.20
                for i in np.where(otra)[0]:
                    f_dia = dias_v[i].date()
                    cand = [x for x in sedes_ids if apert[x] <= f_dia and x != m["id_sede_base"]]
                    misma = [x for x in cand if zona_de[x] == zona_de[m["id_sede_base"]]]
                    pool = misma if (misma and rng.random() < 0.65) else cand
                    if pool:
                        sede_v[i] = rng.choice(pool)
            # hora de ingreso
            horas = np.empty(nv)
            pref = {"MANIANA": [0.68, 0.10, 0.07, 0.15], "MEDIODIA": [0.15, 0.55, 0.12, 0.18],
                    "NOCHE": [0.12, 0.07, 0.09, 0.72]}[s["_franja"]]
            comp = rng.choice(4, size=nv, p=pref)
            medias = np.array([6.9, 12.8, 15.8, 19.2])
            desv = np.array([0.85, 0.9, 1.0, 1.15])
            horas[:] = rng.normal(medias[comp], desv[comp])
            sab = dow_v == 5
            dom = dow_v == 6
            horas[sab] = rng.normal(10.0, 2.0, sab.sum())
            horas[dom] = rng.normal(10.3, 1.6, dom.sum())
            horas = np.where(dow_v < 5, np.clip(horas, 5.0, 22.3), horas)
            horas = np.where(sab, np.clip(horas, 7.0, 18.5), horas)
            horas = np.where(dom, np.clip(horas, 7.0, 16.5), horas)
            minutos_ing = (horas * 60).astype(int)
            dur = np.clip(rng.normal(68 if m["id_plan"] == 1 else 76, 18, nv), 20, 160).astype(int)
            for i in range(nv):
                f_ing = dias_v[i].to_pydatetime() + timedelta(minutes=int(minutos_ing[i]),
                                                              seconds=int(rng.integers(0, 60)))
                filas.append((sig, s["id_socio"], int(sede_v[i]), f_ing,
                              f_ing + timedelta(minutes=int(dur[i]))))
                sig += 1
        return pd.DataFrame(filas, columns=["id_asistencia", "id_socio", "id_sede",
                                            "fecha_hora_ingreso", "fecha_hora_salida"])


# --------------------------------------------------------------------------
# Errores de calidad sembrados (para que el ETL tenga trabajo real)
# --------------------------------------------------------------------------
def ensuciar(socios, pagos, asis, rng):
    log = []
    # 1) Socios duplicados (doble registro: mismo DNI, nombre con otro formato)
    idx = rng.choice(len(socios), size=int(len(socios) * 0.015), replace=False)
    dup = socios.iloc[idx].copy()
    dup["id_socio"] = np.arange(socios.id_socio.max() + 1, socios.id_socio.max() + 1 + len(dup))
    dup["nombres"] = dup["nombres"].str.upper() + "  "
    dup["apellido_paterno"] = " " + dup["apellido_paterno"].str.lower()
    dup["fecha_registro"] = dup["fecha_registro"] + pd.to_timedelta(rng.integers(0, 3, len(dup)), unit="D")
    socios = pd.concat([socios, dup], ignore_index=True)
    log.append(f"socios duplicados por DNI (registro doble, sin membresía): {len(dup)}")

    # 2) Sexo con formatos inconsistentes
    n = len(socios)
    i = rng.random(n) < 0.06
    socios.loc[i, "sexo"] = socios.loc[i, "sexo"].map(
        lambda x: rng.choice(["Masculino", "masc", "m"]) if x == "M" else rng.choice(["Femenino", "fem", "f"]))
    socios.loc[rng.random(n) < 0.008, "sexo"] = None
    log.append(f"sexo con valores no estándar o nulos: {int(i.sum())} + nulos")

    # 3) Distritos con mayúsculas/tildes/espacios inconsistentes
    i = rng.random(n) < 0.10
    def variar(x):
        r = rng.random()
        if r < 0.35:
            return x.upper()
        if r < 0.65:
            for a, b in zip("áéíóúÁÉÍÓÚ", "aeiouAEIOU"):
                x = x.replace(a, b)
            return x
        if r < 0.85:
            return "  " + x.lower()
        return x + " "
    socios.loc[i, "distrito_residencia"] = socios.loc[i, "distrito_residencia"].map(variar)
    log.append(f"distrito_residencia con formato inconsistente: {int(i.sum())}")

    # 4) Email y teléfono faltantes / teléfono con formato distinto
    socios.loc[rng.random(n) < 0.05, "email"] = None
    i = rng.random(n) < 0.07
    socios.loc[i, "telefono"] = "+51 " + socios.loc[i, "telefono"].str[:3] + " " + \
        socios.loc[i, "telefono"].str[3:6] + " " + socios.loc[i, "telefono"].str[6:]
    socios.loc[rng.random(n) < 0.02, "telefono"] = None
    log.append("email nulo ~5%, teléfono con formato '+51 9xx xxx xxx' ~7%, nulo ~2%")

    # 5) Fecha de nacimiento inválida (por defecto del sistema o imposible)
    i = rng.random(n) < 0.006
    socios.loc[i, "fecha_nacimiento"] = pd.Timestamp("1900-01-01")
    j = rng.random(n) < 0.003
    socios.loc[j, "fecha_nacimiento"] = pd.Timestamp("2030-05-01")
    log.append(f"fecha_nacimiento inválida (1900-01-01 / futura): {int(i.sum() + j.sum())}")

    # 6) Pagos duplicados (doble registro de la pasarela)
    idx = rng.choice(len(pagos), size=int(len(pagos) * 0.004), replace=False)
    dup = pagos.iloc[idx].copy()
    dup["id_pago"] = np.arange(pagos.id_pago.max() + 1, pagos.id_pago.max() + 1 + len(dup))
    pagos = pd.concat([pagos, dup], ignore_index=True).sort_values(["fecha_pago", "id_pago"])
    pagos["id_pago_tmp"] = range(1, len(pagos) + 1)
    log.append(f"pagos duplicados (misma membresía, fecha, concepto, monto): {len(dup)}")

    # 7) Asistencias: doble lectura de torniquete, salida nula, salida < ingreso
    idx = rng.choice(len(asis), size=int(len(asis) * 0.010), replace=False)
    dup = asis.iloc[idx].copy()
    dup["fecha_hora_ingreso"] = dup["fecha_hora_ingreso"] + pd.to_timedelta(rng.integers(5, 90, len(dup)), unit="s")
    asis = pd.concat([asis, dup], ignore_index=True).sort_values("fecha_hora_ingreso")
    asis["id_asistencia"] = range(1, len(asis) + 1)
    na = len(asis)
    i = rng.random(na) < 0.03
    asis.loc[i, "fecha_hora_salida"] = pd.NaT
    j = (rng.random(na) < 0.002) & ~i
    asis.loc[j, "fecha_hora_salida"] = asis.loc[j, "fecha_hora_ingreso"] - pd.Timedelta(minutes=30)
    log.append(f"asistencias: doble lectura < 90 s: {len(dup)}; salida nula: {int(i.sum())}; "
               f"salida < ingreso: {int(j.sum())}")
    return socios, pagos, asis, log


# --------------------------------------------------------------------------
# Main
# --------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--escala", type=float, default=1.0)
    ap.add_argument("--salida", default="datos")
    ap.add_argument("--semilla", type=int, default=SEMILLA)
    args = ap.parse_args()
    rng = np.random.default_rng(args.semilla)
    os.makedirs(args.salida, exist_ok=True)

    print("Simulando altas, membresías y pagos...")
    sim = Simulador(args.escala, rng)
    sim.simular_altas()

    memb = pd.DataFrame(sim.membresias)
    pagos = pd.DataFrame(sim.pagos)
    socios = pd.DataFrame(sim.socios)

    # --- recorte al extracto 2024-2025
    fin_ok = memb["fecha_fin"].isna() | (memb["fecha_fin"].map(lambda x: FIN_EXT if pd.isna(x) else x) >= INICIO_EXT)
    memb = memb[fin_ok].copy()
    pagos = pagos[(pagos.fecha_pago >= INICIO_EXT) & (pagos.fecha_pago <= FIN_EXT)
                  & pagos.id_membresia.isin(memb.id_membresia)].copy()
    socios = socios[socios.id_socio.isin(memb.id_socio)].copy()
    # pagos de reintento que caen después del cierre ya están filtrados

    print("Simulando asistencias (puede tardar unos minutos)...")
    sim.membresias = memb.to_dict("records")
    asis = sim.simular_asistencias()

    # --- renumerar socios/membresías para IDs compactos
    mapa_s = {v: i + 1 for i, v in enumerate(sorted(socios.id_socio))}
    socios["id_socio"] = socios.id_socio.map(mapa_s)
    memb["id_socio"] = memb.id_socio.map(mapa_s)
    pagos["id_socio"] = pagos.id_socio.map(mapa_s)
    asis["id_socio"] = asis.id_socio.map(mapa_s)
    mapa_m = {v: i + 1 for i, v in enumerate(sorted(memb.id_membresia))}
    memb["id_membresia"] = memb.id_membresia.map(mapa_m)
    pagos["id_membresia"] = pagos.id_membresia.map(mapa_m)
    pagos = pagos.sort_values(["fecha_pago", "id_pago"])
    pagos["id_pago"] = range(1, len(pagos) + 1)

    for c in ("fecha_nacimiento", "fecha_registro"):
        socios[c] = pd.to_datetime(socios[c])

    socios, pagos, asis, log = ensuciar(socios, pagos, asis, rng)
    pagos["id_pago"] = pagos.pop("id_pago_tmp")

    # --- exportar
    sedes = sim.sedes.copy()
    sedes["horario_lun_vie"] = "05:00-23:00"
    sedes["horario_sab_dom"] = "07:00-19:00"
    sedes["ciudad"] = "Lima"
    sedes.loc[sedes.zona == "Callao", "ciudad"] = "Callao"
    sedes = sedes[["id_sede", "nombre_sede", "distrito", "ciudad", "zona", "aforo",
                   "fecha_apertura", "horario_lun_vie", "horario_sab_dom"]]
    planes = pd.DataFrame(PLANES, columns=["id_plan", "codigo_plan", "nombre_plan",
                                           "acceso_multisede", "clases_grupales", "invitados_mes"])
    precios = pd.DataFrame(PRECIOS, columns=["id_precio", "id_plan", "concepto", "precio",
                                             "vigente_desde", "vigente_hasta"])
    promos = pd.DataFrame(PROMOS, columns=["id_promocion", "codigo_promocion", "nombre_promocion",
                                           "fecha_inicio", "fecha_fin", "dto_inscripcion_pct",
                                           "dto_primer_mes_pct"])

    socios = socios[["id_socio", "dni", "nombres", "apellido_paterno", "apellido_materno", "sexo",
                     "fecha_nacimiento", "distrito_residencia", "email", "telefono",
                     "fecha_registro", "id_sede_base", "canal_registro"]]
    memb = memb[["id_membresia", "id_socio", "id_plan", "id_sede_base", "fecha_inicio",
                 "fecha_fin", "tipo_inicio", "motivo_fin", "id_promocion"]].sort_values("id_membresia")
    pagos = pagos[["id_pago", "id_membresia", "id_socio", "fecha_pago", "concepto", "monto",
                   "metodo_pago", "nro_intento", "estado", "id_promocion"]]
    asis = asis[["id_asistencia", "id_socio", "id_sede", "fecha_hora_ingreso", "fecha_hora_salida"]]

    def guardar(df, nombre, fmt_fecha=None):
        df = df.copy()
        for c in df.columns:
            if pd.api.types.is_datetime64_any_dtype(df[c]):
                f = "%Y-%m-%d %H:%M:%S" if "hora" in c else "%Y-%m-%d"
                df[c] = df[c].dt.strftime(f)
        ruta = os.path.join(args.salida, nombre)
        df.to_csv(ruta, index=False, encoding="utf-8", lineterminator="\r\n")
        print(f"  {nombre:<22} {len(df):>10,} filas")

    print("Exportando CSV:")
    guardar(sedes, "sedes.csv")
    guardar(planes, "planes.csv")
    guardar(precios, "planes_precio.csv")
    guardar(promos, "promociones.csv")
    guardar(socios, "socios.csv")
    guardar(memb, "membresias.csv")
    guardar(pagos, "pagos.csv")
    guardar(asis, "asistencias.csv")

    with open(os.path.join(args.salida, "log_errores_sembrados.txt"), "w", encoding="utf-8") as fh:
        fh.write("Errores de calidad sembrados a propósito (para el ETL)\n")
        fh.write(f"Generado: {datetime.now():%Y-%m-%d %H:%M}  semilla={args.semilla}  escala={args.escala}\n\n")
        for linea in log:
            fh.write(f"- {linea}\n")
    print("Listo.")


if __name__ == "__main__":
    main()
