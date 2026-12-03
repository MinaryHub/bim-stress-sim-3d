//! High-performance native Rust FEM Linear Solver (Banded Cholesky SPD + Sparse CSR PCG)
//! Exposed via C ABI for Dart FFI on Windows (.dll), Linux (.so), macOS (.dylib), and Android (.so).

use std::slice;

/// Returns ABI version (300 = v3.0.0).
#[no_mangle]
pub extern "C" fn fem_core_version() -> u32 {
    300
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
    // 1. In-place upper Cholesky factorization: A = U^T * U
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

        // Rank-1 update of trailing banded submatrix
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

    // 2. Forward substitution: U^T * y = rhs
    let mut y = rhs.to_vec();
    for i in 0..n {
        let row_i = i * bw;
        let yi = y[i] / a[row_i];
        y[i] = yi;
        let max_d = bw.min(n - i);
        for d in 1..max_d {
            let u_id = a[row_i + d];
            if u_id != 0.0 {
                y[i + d] -= u_id * yi;
            }
        }
    }

    // 3. Back substitution: U * x = y
    for i in (0..n).rev() {
        let row_i = i * bw;
        let mut sum = y[i];
        let max_d = bw.min(n - i);
        for d in 1..max_d {
            let u_id = a[row_i + d];
            if u_id != 0.0 {
                sum -= u_id * out_x[i + d];
            }
        }
        out_x[i] = sum / a[row_i];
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
}
