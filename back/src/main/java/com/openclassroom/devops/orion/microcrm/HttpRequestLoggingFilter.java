package com.openclassroom.devops.orion.microcrm;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import net.logstash.logback.argument.StructuredArguments;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;

@Component
public class HttpRequestLoggingFilter extends OncePerRequestFilter {

    private static final Logger LOGGER = LoggerFactory.getLogger(HttpRequestLoggingFilter.class);

    @Override
    protected void doFilterInternal(
            HttpServletRequest request,
            HttpServletResponse response,
            FilterChain filterChain
    ) throws ServletException, IOException {
        long startedAt = System.nanoTime();

        try {
            filterChain.doFilter(request, response);
        } finally {
            int status = response.getStatus();
            long durationMs = (System.nanoTime() - startedAt) / 1_000_000;
            Object[] fields = {
                    StructuredArguments.keyValue("service_name", "microcrm-back"),
                    StructuredArguments.keyValue("http_method", request.getMethod()),
                    StructuredArguments.keyValue("http_path", request.getRequestURI()),
                    StructuredArguments.keyValue("http_status", status),
                    StructuredArguments.keyValue("duration_ms", durationMs)
            };

            if (status >= 500) {
                LOGGER.error("HTTP request completed", fields);
            } else if (status >= 400) {
                LOGGER.warn("HTTP request completed", fields);
            } else {
                LOGGER.info("HTTP request completed", fields);
            }
        }
    }
}
