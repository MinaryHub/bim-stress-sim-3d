//! High-performance native Rust FEM Linear Solver (Banded Cholesky SPD + Sparse CSR PCG)
//! Exposed via C ABI for Dart FFI on Windows (.dll), Linux (.so), macOS (.dylib), and Android (.so).

use std::slice;

/// Returns ABI version (420 = v4.2.0 with Multi-RHS Banded Cholesky, Sparse PCG & Modal Eigenvalue Solver).
#[no_mangle]
pub extern "C" fn fem_core_version() -> u32 {
    420
}

/// Allocates a zero-initialized f64 buffer owned by Rust (cross-platform, zero CRT mismatch).
#[no_mangle]
pub extern "C" fn fem_alloc_f64(len: usize) -> *mut f64 {
    let mut v = vec![0.0_f64; len];
    let ptr = v.as_mut_ptr();
    std::mem::forget(v);
    ptr
}

/// Frees a buffer previously allocated by `fem_alloc_f64`.
#[no_mangle]
pub unsafe extern "C" fn fem_free_f64(ptr: *mut f64, len: usize) {
    if !ptr.is_null() && len > 0 {
        let _ = Vec::from_raw_parts(ptr, len, len);
    }
}

/// Solves a symmetric positive-definite (SPD) linear system A * x = rhs
/// where A is stored in upper-triangular banded format of size `n * bw`
/// (row `i`, column `i + d` is at `a_band[i * bw + d]`, `0 <= d < bw`).
///
/// NOTE: `a_band` is overwritten in-place with the upper Cholesky factor U (A = U^T * U).
/// Returns 0 on success, -1 on invalid arguments.
#[no_mangle]
pub unsafe extern "C" fn solve_banded_spd_f64(
    a_band_ptr: *mut f64,
    rhs_ptr: *const f64,
    out_x_ptr: *mut f64,
    n_in: i32,
    bw_in: i32,
) -> i32 {
    if a_band_ptr.is_null() || rhs_ptr.is_null() || out_x_ptr.is_null() || n_in <= 0 || bw_in <= 0 {
        return -1;
    }
    let n = n_in as usize;
    let bw = bw_in as usize;

    let a = slice::from_raw_parts_mut(a_band_ptr, n * bw);
    let rhs = slice::from_raw_parts(rhs_ptr, n);
    let out_x = slice::from_raw_parts_mut(out_x_ptr, n);

    solve_banded_spd_safe(a, rhs, out_x, n, bw);
    0
}

pub fn solve_banded_spd_safe(a: &mut [f64], rhs: &[f64], out_x: &mut [f64], n: usize, bw: usize) {
    factor_banded_spd_inplace(a, n, bw);
    solve_factored_banded(a, rhs, out_x, n, bw);
}

/// Solves `num_rhs` load cases against the SAME banded SPD stiffness matrix `A`:
///   A * X_k = B_k   for k = 0 .. num_rhs - 1
/// Factors `A = U^T * U` only ONCE (`O(n * bw^2)`), then solves each RHS via cheap
/// forward/back-substitution (`O(num_rhs * n * bw)`), accelerating LC1..LC7 envelope
/// and multi-point safe-zone heatmaps by up to 10x~25x.
#[no_mangle]
pub unsafe extern "C" fn solve_banded_spd_multi_rhs_f64(
    a_band_ptr: *mut f64,
    rhs_batch_ptr: *const f64,
    out_x_batch_ptr: *mut f64,
    n_in: i32,
    bw_in: i32,
    num_rhs_in: i32,
) -> i32 {
    if a_band_ptr.is_null()
        || rhs_batch_ptr.is_null()
        || out_x_batch_ptr.is_null()
        || n_in <= 0
        || bw_in <= 0
        || num_rhs_in <= 0
    {
        return -1;
    }
    let n = n_in as usize;
    let bw = bw_in as usize;
    let num_rhs = num_rhs_in as usize;

    let a = slice::from_raw_parts_mut(a_band_ptr, n * bw);
    let rhs_batch = slice::from_raw_parts(rhs_batch_ptr, num_rhs * n);
    let out_x_batch = slice::from_raw_parts_mut(out_x_batch_ptr, num_rhs * n);

    solve_banded_spd_multi_rhs_safe(a, rhs_batch, out_x_batch, n, bw, num_rhs);
    0
}

pub fn solve_banded_spd_multi_rhs_safe(
    a: &mut [f64],
    rhs_batch: &[f64],
    out_x_batch: &mut [f64],
    n: usize,
    bw: usize,
    num_rhs: usize,
) {
    factor_banded_spd_inplace(a, n, bw);
    for k in 0..num_rhs {
        let offset = k * n;
        solve_factored_banded(
            a,
            &rhs_batch[offset..offset + n],
            &mut out_x_batch[offset..offset + n],
            n,
            bw,
        );
    }
}

/// Solves a large sparse SPD system A * x = rhs in CSR format using
/// Jacobi-Preconditioned Conjugate Gradient (PCG).
/// Returns number of iterations on convergence (>= 0), or -1 on invalid input.
#[no_mangle]
pub unsafe extern "C" fn solve_sparse_pcg_f64(
    row_ptr: *const i32,
    col_idx: *const i32,
    values: *const f64,
    rhs_ptr: *const f64,
    out_x_ptr: *mut f64,
    n_in: i32,
    nnz_in: i32,
    max_iter: i32,
    tol: f64,
) -> i32 {
    if row_ptr.is_null()
        || col_idx.is_null()
        || values.is_null()
        || rhs_ptr.is_null()
        || out_x_ptr.is_null()
        || n_in <= 0
        || nnz_in <= 0
    {
        return -1;
    }

    let n = n_in as usize;
    let nnz = nnz_in as usize;
    let rp = slice::from_raw_parts(row_ptr, n + 1);
    let ci = slice::from_raw_parts(col_idx, nnz);
    let val = slice::from_raw_parts(values, nnz);
    let rhs = slice::from_raw_parts(rhs_ptr, n);
    let x = slice::from_raw_parts_mut(out_x_ptr, n);

    solve_sparse_pcg_safe(rp, ci, val, rhs, x, n, max_iter.max(1) as usize, tol)
}

pub fn solve_sparse_pcg_safe(
    rp: &[i32],
    ci: &[i32],
    val: &[f64],
    rhs: &[f64],
    x: &mut [f64],
    n: usize,
    max_iter: usize,
    tol: f64,
) -> i32 {
    // Extract inverse diagonal for Jacobi preconditioning
    let mut inv_diag = vec![1.0_f64; n];
    for i in 0..n {
        x[i] = 0.0;
        let start = rp[i] as usize;
        let end = rp[i + 1] as usize;
        for idx in start..end {
            if ci[idx] as usize == i {
                let d = val[idx];
                inv_diag[i] = if d.abs() > 1e-12 { 1.0 / d } else { 1.0 };
                break;
            }
        }
    }

    let mut r = rhs.to_vec();
    let mut z = vec![0.0_f64; n];
    let mut p = vec![0.0_f64; n];
    let mut ap = vec![0.0_f64; n];

    let mut rhs_norm_sq = 0.0;
    let mut rz_old = 0.0;
    for i in 0..n {
        rhs_norm_sq += rhs[i] * rhs[i];
        z[i] = inv_diag[i] * r[i];
        p[i] = z[i];
        rz_old += r[i] * z[i];
    }
    if rhs_norm_sq < 1e-24 {
        return 0;
    }
    let tol_sq = tol * tol * rhs_norm_sq;

    for iter in 0..max_iter {
        // ap = A * p
        let mut p_ap = 0.0;
        for i in 0..n {
            let start = rp[i] as usize;
            let end = rp[i + 1] as usize;
            let mut sum = 0.0;
            for idx in start..end {
                sum += val[idx] * p[ci[idx] as usize];
            }
            ap[i] = sum;
            p_ap += p[i] * sum;
        }
        if p_ap.abs() < 1e-24 {
            return iter as i32;
        }
        let alpha = rz_old / p_ap;
        let mut r_norm_sq = 0.0;
        let mut rz_new = 0.0;
        for i in 0..n {
            x[i] += alpha * p[i];
            r[i] -= alpha * ap[i];
            r_norm_sq += r[i] * r[i];
            z[i] = inv_diag[i] * r[i];
            rz_new += r[i] * z[i];
        }
        if r_norm_sq <= tol_sq {
            return (iter + 1) as i32;
        }
        let beta = rz_new / rz_old;
        for i in 0..n {
            p[i] = z[i] + beta * p[i];
        }
        rz_old = rz_new;
    }

    max_iter as i32
}

/// Solves the lowest `num_modes` natural frequencies (Hz) and mode shapes of
/// K * phi = (2*pi*f)^2 * M * phi where K is banded SPD (`n * bw`) and M is diagonal (`n`).
/// NOTE: `a_band_ptr` is overwritten with the upper Cholesky factor U (K = U^T * U).
/// `out_freqs_hz_ptr` has length `num_modes`; `out_modes_ptr` has length `num_modes * n`.
/// Returns number of converged modes (>= 0), or -1 on invalid input.
#[no_mangle]
pub unsafe extern "C" fn solve_modal_banded_f64(
    a_band_ptr: *mut f64,
    mass_diag_ptr: *const f64,
    out_freqs_hz_ptr: *mut f64,
    out_modes_ptr: *mut f64,
    n_in: i32,
    bw_in: i32,
    num_modes_in: i32,
    max_iter_in: i32,
) -> i32 {
    if a_band_ptr.is_null()
        || mass_diag_ptr.is_null()
        || out_freqs_hz_ptr.is_null()
        || out_modes_ptr.is_null()
        || n_in <= 0
        || bw_in <= 0
        || num_modes_in <= 0
    {
        return -1;
    }
    let n = n_in as usize;
    let bw = bw_in as usize;
    let num_modes = (num_modes_in as usize).min(n);
    let max_iter = max_iter_in.max(10) as usize;

    let a = slice::from_raw_parts_mut(a_band_ptr, n * bw);
    let m_diag = slice::from_raw_parts(mass_diag_ptr, n);
    let out_freqs = slice::from_raw_parts_mut(out_freqs_hz_ptr, num_modes);
    let out_modes = slice::from_raw_parts_mut(out_modes_ptr, num_modes * n);

    solve_modal_banded_safe(a, m_diag, out_freqs, out_modes, n, bw, num_modes, max_iter)
}

fn factor_banded_spd_inplace(a: &mut [f64], n: usize, bw: usize) {
    for i in 0..n {
        let row_i = i * bw;
        let diag = a[row_i];
        let pivot = if diag > 1e-12 { diag.sqrt() } else { 1e-6 };
        a[row_i] = pivot;
        let inv_pivot = 1.0 / pivot;

        let max_d = bw.min(n - i);
        for d in 1..max_d {
            a[row_i + d] *= inv_pivot;
        }
        for d in 1..max_d {
            let u_id = a[row_i + d];
            if u_id == 0.0 {
                continue;
            }
            let row_j = (i + d) * bw;
            for k in d..max_d {
                let u_ik = a[row_i + k];
                if u_ik != 0.0 {
                    a[row_j + (k - d)] -= u_id * u_ik;
                }
            }
        }
    }
}

fn solve_factored_banded(u: &[f64], rhs: &[f64], out_x: &mut [f64], n: usize, bw: usize) {
    let mut y = rhs.to_vec();
    for i in 0..n {
        let row_i = i * bw;
        let yi = y[i] / u[row_i];
        y[i] = yi;
        let max_d = bw.min(n - i);
        for d in 1..max_d {
            let u_id = u[row_i + d];
            if u_id != 0.0 {
                y[i + d] -= u_id * yi;
            }
        }
    }
    for i in (0..n).rev() {
        let row_i = i * bw;
        let mut sum = y[i];
        let max_d = bw.min(n - i);
        for d in 1..max_d {
            let u_id = u[row_i + d];
            if u_id != 0.0 {
                sum -= u_id * out_x[i + d];
            }
        }
        out_x[i] = sum / u[row_i];
    }
}

pub fn solve_modal_banded_safe(
    a: &mut [f64],
    m_diag: &[f64],
    out_freqs: &mut [f64],
    out_modes: &mut [f64],
    n: usize,
    bw: usize,
    num_modes: usize,
    max_iter: usize,
) -> i32 {
    factor_banded_spd_inplace(a, n, bw);

    let mut converged = 0usize;
    let mut rhs = vec![0.0_f64; n];
    let mut y = vec![0.0_f64; n];
    let mut v = vec![0.0_f64; n];
    let two_pi = 2.0 * std::f64::consts::PI;

    for mode_idx in 0..num_modes {
        // Deterministic rich initial trial vector (avoids symmetry cancellation)
        for i in 0..n {
            let phase = ((mode_idx + 1) as f64) * ((i + 1) as f64) * 1.13 + (i as f64) * 0.37;
            v[i] = phase.sin() + 0.5 * (phase * 0.61).cos();
        }

        // Initial M-orthogonalization against previous modes
        for prev in 0..converged {
            let base = prev * n;
            let mut dot = 0.0;
            for i in 0..n {
                dot += v[i] * m_diag[i] * out_modes[base + i];
            }
            for i in 0..n {
                v[i] -= dot * out_modes[base + i];
            }
        }
        let mut norm_m = 0.0;
        for i in 0..n {
            norm_m += v[i] * m_diag[i] * v[i];
        }
        if norm_m <= 1e-24 {
            break;
        }
        let inv_n = 1.0 / norm_m.sqrt();
        for i in 0..n {
            v[i] *= inv_n;
        }

        let mut lambda = 0.0;
        for _iter in 0..max_iter {
            // rhs = M * v
            for i in 0..n {
                rhs[i] = m_diag[i] * v[i];
            }
            // Solve K * y = M * v
            solve_factored_banded(a, &rhs, &mut y, n, bw);

            // Deflate against converged M-orthonormal modes
            for prev in 0..converged {
                let base = prev * n;
                let mut dot = 0.0;
                for i in 0..n {
                    dot += y[i] * m_diag[i] * out_modes[base + i];
                }
                for i in 0..n {
                    y[i] -= dot * out_modes[base + i];
                }
            }

            // Rayleigh quotient: mu = v^T M y = 1 / lambda
            let mut v_m_y = 0.0;
            let mut y_m_y = 0.0;
            for i in 0..n {
                let my = m_diag[i] * y[i];
                v_m_y += v[i] * my;
                y_m_y += y[i] * my;
            }
            if y_m_y <= 1e-24 || v_m_y.abs() <= 1e-24 {
                break;
            }
            let next_lambda = (1.0 / v_m_y).max(0.0);
            let inv_ym = 1.0 / y_m_y.sqrt();
            for i in 0..n {
                v[i] = y[i] * inv_ym;
            }
            if lambda > 0.0 && ((next_lambda - lambda).abs() / lambda.max(1e-12)) < 1e-8 {
                lambda = next_lambda;
                break;
            }
            lambda = next_lambda;
        }

        if lambda > 0.0 && lambda.is_finite() {
            out_freqs[converged] = lambda.sqrt() / two_pi;
            let base = converged * n;
            // Store M-orthonormal mode in out_modes
            out_modes[base..base + n].copy_from_slice(&v);
            converged += 1;
        }
    }

    converged as i32
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_banded_cholesky_exact() {
        // 3x3 SPD tridiagonal: [[4, -1, 0], [-1, 4, -1], [0, -1, 4]] * [1, 2, 3]^T = [2, 4, 10]^T
        let mut a = vec![
            4.0, -1.0,
            4.0, -1.0,
            4.0,  0.0,
        ];
        let rhs = vec![2.0, 4.0, 10.0];
        let mut x = vec![0.0; 3];
        solve_banded_spd_safe(&mut a, &rhs, &mut x, 3, 2);
        assert!((x[0] - 1.0).abs() < 1e-12);
        assert!((x[1] - 2.0).abs() < 1e-12);
        assert!((x[2] - 3.0).abs() < 1e-12);
    }

    #[test]
    fn test_sparse_pcg_exact() {
        let rp = vec![0, 2, 5, 7];
        let ci = vec![0, 1, 0, 1, 2, 1, 2];
        let val = vec![4.0, -1.0, -1.0, 4.0, -1.0, -1.0, 4.0];
        let rhs = vec![2.0, 4.0, 10.0];
        let mut x = vec![0.0; 3];
        let iters = solve_sparse_pcg_safe(&rp, &ci, &val, &rhs, &mut x, 3, 50, 1e-12);
        assert!(iters > 0 && iters <= 10);
        assert!((x[0] - 1.0).abs() < 1e-10);
        assert!((x[1] - 2.0).abs() < 1e-10);
        assert!((x[2] - 3.0).abs() < 1e-10);
    }

    #[test]
    fn test_modal_tridiagonal_eigenvalues() {
        // 3-DOF spring-mass chain (k=100, m=1): exact eigenvalues of [[2,-1,0],[-1,2,-1],[0,-1,2]] * 100
        // are 100*(2 - sqrt(2)), 100*2, 100*(2 + sqrt(2)).
        let mut k = vec![
            200.0, -100.0,
            200.0, -100.0,
            200.0,    0.0,
        ];
        let m = vec![1.0, 1.0, 1.0];
        let mut freqs = vec![0.0; 3];
        let mut modes = vec![0.0; 9];
        let count = solve_modal_banded_safe(&mut k, &m, &mut freqs, &mut modes, 3, 2, 3, 80);
        assert_eq!(count, 3);
        let two_pi = 2.0 * std::f64::consts::PI;
        let expected_f1 = (100.0 * (2.0 - 2.0_f64.sqrt())).sqrt() / two_pi;
        let expected_f2 = (200.0_f64).sqrt() / two_pi;
        let expected_f3 = (100.0 * (2.0 + 2.0_f64.sqrt())).sqrt() / two_pi;
        assert!((freqs[0] - expected_f1).abs() < 1e-5);
        assert!((freqs[1] - expected_f2).abs() < 1e-5);
        assert!((freqs[2] - expected_f3).abs() < 1e-5);
    }

    #[test]
    fn test_banded_cholesky_multi_rhs_exact() {
        let mut a = vec![
            4.0, -1.0,
            4.0, -1.0,
            4.0,  0.0,
        ];
        // RHS 0 -> x = [1, 2, 3]; RHS 1 -> x = [3, 2, 1]
        let rhs_batch = vec![2.0, 4.0, 10.0, 10.0, 4.0, 2.0];
        let mut out_batch = vec![0.0; 6];
        solve_banded_spd_multi_rhs_safe(&mut a, &rhs_batch, &mut out_batch, 3, 2, 2);
        assert!((out_batch[0] - 1.0).abs() < 1e-12);
        assert!((out_batch[1] - 2.0).abs() < 1e-12);
        assert!((out_batch[2] - 3.0).abs() < 1e-12);
        assert!((out_batch[3] - 3.0).abs() < 1e-12);
        assert!((out_batch[4] - 2.0).abs() < 1e-12);
        assert!((out_batch[5] - 1.0).abs() < 1e-12);
    }
}

