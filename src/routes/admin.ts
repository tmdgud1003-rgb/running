import { Router } from "express";
import { pool } from "../config/database";
import { isAdmin, verifyToken } from "../middleware/auth";

export const adminRouter = Router();

const tiers = new Set(["IRON", "BRONZE", "SILVER", "GOLD", "PLATINUM", "DIAMOND", "CHALLENGER"]);

adminRouter.post("/raids", verifyToken, isAdmin, async (req, res) => {
  const {
    bossName,
    startTime,
    durationMin,
    durationMinutes: legacyDurationMinutes,
    difficultyTier,
    targetKmPerUser,
    targetDistanceKm: legacyTargetKmPerUser,
  } = req.body as {
    bossName?: unknown;
    startTime?: unknown;
    durationMin?: unknown;
    durationMinutes?: unknown;
    difficultyTier?: unknown;
    targetKmPerUser?: unknown;
    targetDistanceKm?: unknown;
  };
  const duration = durationMin ?? legacyDurationMinutes;
  const targetKm = targetKmPerUser ?? legacyTargetKmPerUser;
  const tier = difficultyTier ?? "IRON";
  const startsAt = typeof startTime === "string" ? new Date(startTime) : new Date(Number.NaN);
  if (
    typeof bossName !== "string" ||
    !bossName.trim() ||
    !Number.isFinite(startsAt.getTime()) ||
    typeof duration !== "number" ||
    !Number.isFinite(duration) ||
    duration <= 0 ||
    !Number.isInteger(duration) ||
    typeof tier !== "string" ||
    !tiers.has(tier) ||
    typeof targetKm !== "number" ||
    !Number.isFinite(targetKm) ||
    targetKm <= 0
  ) {
    res.status(400).json({ error: "Valid boss, start time, duration, and target distance are required." });
    return;
  }

  try {
    const result = await pool.query(
      `INSERT INTO raids (
         boss_name, created_by, start_time, end_time, difficulty_tier,
         target_km_per_user, total_hp_km, remaining_hp_km, status
       )
       VALUES ($1, $2, $3, $3 + ($4 * INTERVAL '1 minute'), $5, $6, 0, 0, 'SCHEDULED')
       RETURNING *`,
      [bossName.trim(), req.authUser?.userId, startsAt, duration, tier, targetKm],
    );
    res.status(201).json({ raid: result.rows[0] });
  } catch (error) {
    console.error("Raid creation failed.", error);
    res.status(503).json({ error: "Raid creation is temporarily unavailable." });
  }
});
