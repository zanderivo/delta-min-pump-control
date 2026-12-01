function H = stat_helpers()
%STAT_HELPERS Shared statistics: bootstrap CI, paired comparison, Holm correction.
H.ci = @boot_mean_ci;
H.paired = @paired_cmp;
H.holm = @holm;
end

function [m, lo, hi, sd, n] = boot_mean_ci(x)
x = x(~isnan(x)); n = numel(x);
if n == 0, m = NaN; lo = NaN; hi = NaN; sd = NaN; return; end
m = mean(x); sd = std(x);
if n < 2 || sd == 0, lo = m; hi = m; return; end
rs = RandStream('mrg32k3a', 'Seed', 2026);
B = 10000; idx = randi(rs, n, n, B);
bm = mean(x(idx), 1);
q = prctile(bm, [2.5 97.5]); lo = q(1); hi = q(2);
end

function R = paired_cmp(a, b)
%PAIRED_CMP Paired comparison of a (proposed) vs b (reference) over matched seeds.
ok = ~isnan(a) & ~isnan(b); a = a(ok); b = b(ok); n = numel(a);
R = struct('n', n, 'mean_a', NaN, 'mean_b', NaN, 'diff', NaN, 'diff_lo', NaN, 'diff_hi', NaN, ...
    'pct', NaN, 'pct_lo', NaN, 'pct_hi', NaN, 'p', NaN, 'r_rb', NaN);
if n == 0, return; end
d = a - b;
R.mean_a = mean(a); R.mean_b = mean(b); R.diff = mean(d);
rs = RandStream('mrg32k3a', 'Seed', 2027);
B = 10000; idx = randi(rs, n, n, B);
bd = mean(d(idx), 1); q = prctile(bd, [2.5 97.5]); R.diff_lo = q(1); R.diff_hi = q(2);
if abs(R.mean_b) > 1e-12
    R.pct = 100 * R.diff / R.mean_b;
    br = 100 * (mean(a(idx), 1) - mean(b(idx), 1)) ./ mean(b(idx), 1);
    br = br(isfinite(br));
    if ~isempty(br), q = prctile(br, [2.5 97.5]); R.pct_lo = q(1); R.pct_hi = q(2); end
end
if all(abs(d) < 1e-12)
    R.p = 1; R.r_rb = 0;
else
    R.p = signrank(a, b);
    dn = d(abs(d) >= 1e-12); rk = tiedrank(abs(dn));
    R.r_rb = (sum(rk(dn > 0)) - sum(rk(dn < 0))) / sum(rk);
end
end

function padj = holm(p)
p = p(:); m = sum(~isnan(p)); padj = nan(size(p));
[ps, o] = sort(p); ps = ps(~isnan(ps)); o = o(1:numel(ps));
adj = min(1, cummax((m - (0:numel(ps)-1)') .* ps));
padj(o) = adj;
end
