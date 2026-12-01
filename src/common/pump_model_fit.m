function pm = pump_model_fit(csvFile)
%PUMP_MODEL_FIT Least-squares quadratic fit H(Q) = H0 - c1*Q - c2*Q^2 to the datasheet curve (D5).
%   Returns coefficients plus fit-accuracy statistics (used for the model-accuracy table).
T = readtable(csvFile);
Q = T.Q_Lmin(:); H = T.H_m(:);
A = [ones(size(Q)), -Q, -Q.^2];
c = A \ H;
Hfit = A * c;
res = H - Hfit;
pm.H0 = c(1); pm.c1 = c(2); pm.c2 = c(3);
pm.Q_tab = Q; pm.H_tab = H; pm.H_fit = Hfit;
pm.rmse_m = sqrt(mean(res.^2));
pm.max_abs_err_m = max(abs(res));
pm.r2 = 1 - sum(res.^2) / sum((H - mean(H)).^2);
pm.Q_max_datasheet = max(Q);
end
