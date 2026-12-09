import { Router } from "express";
import { pool } from "../config/database";
import { verifyToken } from "../middleware/auth";

export const raidsRouter = Router();

raidsRouter.get("/", verifyToken, async (_req, res) => {
  try {
    const result = await pool.query<{
      id: string;
      boss_name: string;
      start_time: Date;
      end_time: Date;
      duration_min: string;
      difficulty_tier: string;
      target_km_per_user: string;
      total_hp_km: string;
      remaining_hp_km: string;
      status: string;
    }>(
      `SELECT id, boss_name, start_time, end_time,
              EXTRACT(EPOCH FROM (end_time - start_time)) / 60 AS duration_min,
              difficulty_tier, target_km_per_user, total_hp_km, remaining_hp_km, status
       FROM raids
       WHERE status IN ('WAITING', 'RUNNING')
       ORDER BY start_time ASC, id ASC`,
    );

    res.json({
      raids: result.rows.map((raid) => ({
        id: raid.id,
        bossName: raid.boss_name,
        startTime: raid.start_time,
        endTime: raid.end_time,
        durationMin: Number(raid.duration_min),
        difficultyTier: raid.difficulty_tier,
        targetKmPerUser: Number(raid.target_km_per_user),
        totalHp: Number(raid.total_hp_km),
        remainingHp: Number(raid.remaining_hp_km),
        status: raid.status,
      })),
    });
  } catch (error) {
    console.error("Raid list lookup failed.", error);
    res.status(503).json({ error: "Raid data is temporarily unavailable." });
  }
});
